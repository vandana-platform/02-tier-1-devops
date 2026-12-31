# fixture.tf
# Test fixture. It is not part of what this project provides.
#
# It exists only to prove behavior: one small instance in a private subnet reads the password RDS
# keeps in AWS Secrets Manager, logs in to the database and reports on its console what happened.
#
# Nothing here is created unless enable_test_fixture is true. The default is false, and then the
# image lookup below does not run either.
# The instance has no public address, no key pair and no inbound rule. The VPC has no way to the
# internet, so AWS Secrets Manager is reached through an interface endpoint.

locals {
  fixture_count = var.enable_test_fixture ? 1 : 0
}

data "aws_ami" "fixture" {
  count       = local.fixture_count
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-2023.*-kernel-6.18-x86_64"]
  }
}

resource "aws_security_group" "fixture" {
  count       = local.fixture_count
  name        = "${var.project_name}-fixture-sg"
  description = "Test fixture. No inbound rule. HTTPS out, inside the VPC only"
  vpc_id      = aws_vpc.main.id

  ingress = []

  egress {
    description = "HTTPS to the endpoint, inside the VPC"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = [aws_vpc.main.cidr_block]
  }

  tags = {
    Name = "${var.project_name}-fixture-sg"
    Role = "test-fixture"
  }
}

resource "aws_security_group" "endpoint" {
  count       = local.fixture_count
  name        = "${var.project_name}-endpoint-sg"
  description = "Endpoint of the test fixture. HTTPS in from the fixture only. No outbound rule"
  vpc_id      = aws_vpc.main.id

  ingress {
    description     = "HTTPS from the test fixture"
    from_port       = 443
    to_port         = 443
    protocol        = "tcp"
    security_groups = [aws_security_group.fixture[0].id]
  }

  egress = []

  tags = {
    Name = "${var.project_name}-endpoint-sg"
    Role = "test-fixture"
  }
}

# Through this endpoint the one secret can be read and nothing else can be asked.
resource "aws_vpc_endpoint" "secretsmanager" {
  count               = local.fixture_count
  vpc_id              = aws_vpc.main.id
  service_name        = "com.amazonaws.${var.aws_region}.secretsmanager"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = [aws_subnet.private_a.id]
  security_group_ids  = [aws_security_group.endpoint[0].id]
  private_dns_enabled = true

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = "*"
      Action    = "secretsmanager:GetSecretValue"
      Resource  = aws_db_instance.main.master_user_secret[0].secret_arn
    }]
  })

  tags = {
    Name = "${var.project_name}-secretsmanager-endpoint"
    Role = "test-fixture"
  }
}

resource "aws_iam_role" "fixture" {
  count = local.fixture_count
  name  = "${var.project_name}-fixture-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Principal = {
        Service = "ec2.amazonaws.com"
      }
      Action = "sts:AssumeRole"
    }]
  })

  tags = {
    Name = "${var.project_name}-fixture-role"
    Role = "test-fixture"
  }
}

# One action on one secret. No wildcard.
resource "aws_iam_role_policy" "fixture" {
  count = local.fixture_count
  name  = "${var.project_name}-fixture-secret-read"
  role  = aws_iam_role.fixture[0].id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = "secretsmanager:GetSecretValue"
      Resource = aws_db_instance.main.master_user_secret[0].secret_arn
    }]
  })
}

resource "aws_iam_instance_profile" "fixture" {
  count = local.fixture_count
  name  = "${var.project_name}-fixture-profile"
  role  = aws_iam_role.fixture[0].name

  tags = {
    Name = "${var.project_name}-fixture-profile"
    Role = "test-fixture"
  }
}

resource "aws_instance" "fixture" {
  count                       = local.fixture_count
  ami                         = data.aws_ami.fixture[0].id
  instance_type               = "t3.micro"
  subnet_id                   = aws_subnet.private_a.id
  vpc_security_group_ids      = [aws_security_group.client.id, aws_security_group.fixture[0].id]
  associate_public_ip_address = false
  iam_instance_profile        = aws_iam_instance_profile.fixture[0].name

  metadata_options {
    http_endpoint = "enabled"
    http_tokens   = "required"
  }

  root_block_device {
    volume_type = "gp3"
    encrypted   = true
  }

  # Runs once, at the first boot, and writes one labelled line of fixed words and codes to the
  # console. It speaks the PostgreSQL protocol with the standard library of Python, because the
  # instance can install nothing. The password is held in memory only: it is never printed, never
  # written to a file and never on a command line. Of an error only a code or a fixed word is kept,
  # because a message can name an address, a user or the account.
  user_data = <<-EOT
    #!/usr/bin/python3
    import base64, hashlib, hmac, ipaddress, json, os, re, socket, ssl, struct, subprocess, time

    HOST = "${aws_db_instance.main.address}"
    PORT = 5432
    DATABASE = "${aws_db_instance.main.db_name}"
    USER = "${var.db_username}"
    SECRET = "${aws_db_instance.main.master_user_secret[0].secret_arn}"
    REGION = "${var.aws_region}"
    NETWORK = "${aws_vpc.main.cidr_block}"
    AUTHORITY = """${file("${path.module}/certs/rds-ca-rsa2048-g1-us-east-1.crt")}"""

    names = ("address", "port", "plain", "tls", "certificate", "secret", "tries", "login", "major", "user", "encrypted", "row", "wrong")
    seen = {name: "not-seen" for name in names}


    class Refused(Exception):
        """The server refused. Holds the five characters of its error code and nothing else."""


    def take(sock, size):
        data = b""
        while len(data) < size:
            part = sock.recv(size - len(data))
            if not part:
                raise EOFError
            data += part
        return data


    def message(sock):
        kind = take(sock, 1)
        body = take(sock, struct.unpack("!I", take(sock, 4))[0] - 4)
        if kind == b"E":
            code = [f[1:].decode() for f in body.split(b"\0") if f[:1] == b"C"]
            raise Refused(code[0] if code and re.fullmatch("[0-9A-Z]{5}", code[0]) else "no-code")
        return kind, body


    def send(sock, kind, body):
        sock.sendall(kind + struct.pack("!I", len(body) + 4) + body)


    def start(sock):
        text = b"user\0" + USER.encode() + b"\0database\0" + DATABASE.encode() + b"\0\0"
        send(sock, b"", struct.pack("!I", 196608) + text)


    def connect():
        return socket.create_connection((HOST, PORT), timeout=10)


    def encrypted():
        sock = connect()
        send(sock, b"", struct.pack("!I", 80877103))
        if take(sock, 1) != b"S":
            raise ssl.SSLError("not offered")
        context = ssl.create_default_context(cadata=AUTHORITY)
        return context.wrap_socket(sock, server_hostname=HOST)


    def login(sock, password):
        """SCRAM-SHA-256, RFC 5802 and RFC 7677, without channel binding. The password never leaves this function."""
        start(sock)
        kind, body = message(sock)
        if kind != b"R" or body[:4] != struct.pack("!I", 10) or b"SCRAM-SHA-256" not in body[4:].split(b"\0"):
            raise ValueError
        first = "n=,r=" + base64.b64encode(os.urandom(18)).decode()
        opening = ("n,," + first).encode()
        send(sock, b"p", b"SCRAM-SHA-256\0" + struct.pack("!I", len(opening)) + opening)
        reply = message(sock)[1][4:].decode()
        part = dict(item.split("=", 1) for item in reply.split(","))
        if not part["r"].startswith(first[5:]):
            raise ValueError
        salted = hashlib.pbkdf2_hmac("sha256", password.encode(), base64.b64decode(part["s"]), int(part["i"]))
        client = hmac.digest(salted, b"Client Key", "sha256")
        final = "c=biws,r=" + part["r"]
        signed = ",".join((first, reply, final)).encode()
        proof = bytes(a ^ b for a, b in zip(client, hmac.digest(hashlib.sha256(client).digest(), signed, "sha256")))
        send(sock, b"p", (final + ",p=" + base64.b64encode(proof).decode()).encode())
        answer = message(sock)[1][4:].decode()
        server = hmac.digest(hmac.digest(salted, b"Server Key", "sha256"), signed, "sha256")
        if answer != "v=" + base64.b64encode(server).decode():
            raise ValueError
        while message(sock)[0] != b"Z":
            pass


    def ask(sock, text):
        """One simple query. Returns the fields of its last row."""
        send(sock, b"Q", text.encode() + b"\0")
        fields = []
        while True:
            kind, body = message(sock)
            if kind == b"Z":
                return fields
            if kind == b"D":
                fields, at = [], 2
                for _ in range(struct.unpack("!H", body[:2])[0]):
                    size = struct.unpack("!i", body[at:at + 4])[0]
                    fields.append(body[at + 4:at + 4 + max(size, 0)].decode())
                    at += 4 + max(size, 0)


    def read_secret():
        """The password RDS keeps, or an empty text. A new permission can take a moment to work."""
        command = ["aws", "secretsmanager", "get-secret-value", "--region", REGION, "--secret-id", SECRET,
                   "--query", "SecretString", "--output", "text", "--cli-connect-timeout", "5", "--cli-read-timeout", "10"]
        for number in range(1, 31):
            seen["tries"] = str(number)
            done = subprocess.run(command, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=120)
            if done.returncode == 0:
                held = json.loads(done.stdout)
                seen["secret"] = "read" if held["username"] == USER else "other-user"
                return held["password"]
            code = re.search(rb"An error occurred \(([A-Za-z]+)\)", done.stderr)
            seen["secret"] = code[1].decode() if code else "no-error-code"
            time.sleep(10)
        return ""


    def check_network():
        found = {item[4][0] for item in socket.getaddrinfo(HOST, PORT, type=socket.SOCK_STREAM)}
        inside = all(ipaddress.ip_address(one) in ipaddress.ip_network(NETWORK) for one in found)
        seen["address"] = "inside" if found and inside else "outside"
        for _ in range(30):
            try:
                connect().close()
                seen["port"] = "open"
                return
            except OSError:
                seen["port"] = "no-answer"
                time.sleep(10)


    def check_plain():
        with connect() as sock:
            start(sock)
            try:
                message(sock)
                seen["plain"] = "accepted"
            except Refused as refusal:
                seen["plain"] = str(refusal)


    def check_encrypted():
        try:
            with encrypted() as sock:
                seen["tls"], seen["certificate"] = sock.version(), "verified"
        except ssl.SSLCertVerificationError:
            seen["certificate"] = "refused"


    def check_login():
        password = read_secret()
        if not password:
            return
        with encrypted() as sock:
            try:
                login(sock, password)
            except Refused as refusal:
                seen["login"] = str(refusal)
                return
            finally:
                password = ""
            seen["login"] = "ok"
            major, user, secure = ask(sock, "SELECT current_setting('server_version_num')::int / 10000, current_user, "
                                            "(SELECT ssl FROM pg_stat_ssl WHERE pid = pg_backend_pid())")
            seen["major"] = major if major.isdigit() else "unreadable"
            seen["user"] = "expected" if user == USER else "other"
            seen["encrypted"] = "yes" if secure == "t" else "no"
            ask(sock, "CREATE TEMPORARY TABLE fixture_check (word text)")
            ask(sock, "INSERT INTO fixture_check VALUES ('written')")
            seen["row"] = "read-back" if ask(sock, "SELECT word FROM fixture_check") == ["written"] else "not-read-back"


    def check_wrong():
        # Only after a login that worked, so that a refusal cannot come from anything else.
        if seen["login"] != "ok":
            return
        with encrypted() as sock:
            try:
                login(sock, "this-is-not-the-password")
                seen["wrong"] = "accepted"
            except Refused as refusal:
                seen["wrong"] = str(refusal)


    broken = []
    for step in (check_network, check_plain, check_encrypted, check_login, check_wrong):
        try:
            step()
        except Exception:
            broken.append(step.__name__.replace("_", "-"))
    line = "DB-FIXTURE " + " ".join(name + "=" + seen[name] for name in names) + " broken=" + (",".join(broken) or "none")
    with open("/dev/console", "w") as console:
        console.write("\n" + line + "\n")
  EOT

  tags = {
    Name = "${var.project_name}-fixture"
    Role = "test-fixture"
  }

  # The way to the secret, and the permission, are there before the instance asks.
  depends_on = [
    aws_iam_role_policy.fixture,
    aws_vpc_endpoint.secretsmanager,
  ]
}
