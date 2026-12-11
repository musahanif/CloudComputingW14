# Sports Ticketing API on AWS (Track B: EC2 + Docker + ECR)

A REST API for selling seats to sports events (football, volleyball, Muay Thai, basketball, ...).
It runs as **two Docker containers on one Amazon EC2 instance**. The API image is stored in **Amazon ECR**,
and the data lives in **PostgreSQL** on the instance's **EBS** volume.

| | |
|---|---|
| **Use case** | Sports event ticketing: list seats, buy a seat, manage inventory |
| **Track** | B: Containers (EC2 + Docker + ECR) |
| **Entity** | `Ticket` (one seat at one event) with full CRUD + a `purchase` action |
| **Services (containers)** | `ticketing-api` (FastAPI) and `ticketing-db` (PostgreSQL 16) |
| **Built image** | `sports-ticketing-api` → pushed to Amazon ECR |

---

> **Deployment status (Learner Lab, 11 Dec 2026):** live on EC2 `i-02ad047f6aa025577` (`ticketing-sg`, `LabInstanceProfile`).
> All automated tests passed: functional 11/11, persistence 4/4, security 18/18, failure/recovery 5/5.
> **ECR note:** in this Learner Lab account, `ecr:CreateRepository` is denied for both `LabRole` and the console user
> (AccessDeniedException: "no identity-based policy allows the ecr:CreateRepository action"). So the image is built on the instance with `docker build`, and `deploy.sh` falls back to that automatically.
> `build-and-push.sh` is the ECR path and works unchanged in any account where ECR is permitted.

## 1. Architecture (as built)

![Architecture diagram](docs/architecture.png)

### Request / data flow
1. A client (browser, `curl`, test script) sends HTTP to the instance's public IP on **port 80**. The request comes in through the **Internet Gateway** and the **Security Group**.
2. Docker maps host port **80 → 8000** of the `ticketing-api` container (FastAPI + Uvicorn).
3. The API validates the request (Pydantic) and checks the `X-API-Key` header on writes. It then queries PostgreSQL over the **private Docker network** `backend` (`db:5432`) using SQLAlchemy with bound parameters.
4. PostgreSQL stores rows in the Docker named volume **`pgdata`**, which sits on the instance's **EBS** volume.
5. JSON goes back the same way.

```mermaid
sequenceDiagram
    participant C as Client
    participant SG as IGW + Security Group (80)
    participant API as ticketing-api (FastAPI :8000)
    participant DB as ticketing-db (PostgreSQL :5432)
    participant V as EBS volume (pgdata)
    C->>SG: POST /tickets/7/purchase (X-API-Key)
    SG->>API: host :80 → container :8000
    API->>API: validate body, check API key
    API->>DB: SELECT ... FOR UPDATE; UPDATE tickets SET status='SOLD'
    DB->>V: write WAL / data files
    DB-->>API: OK
    API-->>C: 200 {"status":"SOLD", ...}
```

### IAM
* The EC2 instance uses the Learner Lab instance profile **`LabInstanceProfile`** (role `LabRole`).
* The AWS CLI on the instance gets **temporary credentials from the instance metadata service (IMDSv2)**. It uses them to create the ECR repo, push the image and pull the image. **No access keys are stored on the server or in this repository.**
* Learner Lab does not allow creating custom IAM roles, so `LabRole` is used. In a real account I would make a least-privilege role with only `ecr:GetAuthorizationToken`, `ecr:BatchGetImage`, `ecr:GetDownloadUrlForLayer` (and push permissions only on the build machine).

### Network
* Default VPC `172.31.0.0/16`, one **public subnet**, Internet Gateway route `0.0.0.0/0`.
* **Security Group `ticketing-sg`**: inbound **80/tcp from anywhere**, **22/tcp from my IP only**. Nothing else is allowed in.
* The database container has **no published port**. It can only be reached from the API container on the private Docker bridge network. Even if someone added 5432 to the Security Group, nothing would be listening on the host.

## 2. AWS services used

| Service | What it is used for |
|---|---|
| **Amazon EC2** (t3.micro, Amazon Linux 2023) | Docker host that runs both containers |
| **Amazon ECR** | Private registry for the `sports-ticketing-api` image (scan on push enabled) |
| **Amazon EBS** (gp3 root volume) | Persistent storage for the PostgreSQL data volume |
| **Amazon VPC** (default VPC, public subnet, IGW, route table) | Networking |
| **Security Groups** | Instance firewall (80 public, 22 my IP only) |
| **AWS IAM** (LabRole / LabInstanceProfile) | Lets the instance use ECR without access keys |

Software: Python 3.12, FastAPI, SQLAlchemy 2, PostgreSQL 16, Docker, Docker Compose v2.

## 3. API endpoints

Interactive docs (Swagger UI): `http://<EC2-public-IP>/docs`. Use the **Authorize** button to enter the API key.

| Method | Path | Auth | Description | Success | Errors |
|---|---|---|---|---|---|
| GET | `/` | – | Service info | 200 | |
| GET | `/health` | – | Readiness: API **and** DB reachable | 200 | 503 if DB down |
| GET | `/health/live` | – | Liveness (used by Docker HEALTHCHECK) | 200 | |
| **POST** | `/tickets` | API key | **Create** a ticket (seat) | 201 | 401, 409 duplicate seat, 422 |
| **GET** | `/tickets` | – | **List** tickets. Filters: `sport`, `status`, `event`, `limit`, `offset` | 200 | 422 |
| **GET** | `/tickets/{id}` | – | **Read** one ticket | 200 | 404 |
| **PUT** | `/tickets/{id}` | API key | **Update** (partial): price, seat, status ... | 200 | 401, 404, 409, 422 |
| **DELETE** | `/tickets/{id}` | API key | **Delete** a ticket | 204 | 401, 404 |
| POST | `/tickets/{id}/purchase` | API key | Buy an AVAILABLE seat → SOLD | 200 | 401, 404, **409 already sold**, 422 |

`Ticket` fields: `id, event_name, sport, venue, event_date, section, seat_row, seat_number, price, status (AVAILABLE|SOLD|CANCELLED), holder_name, holder_email, created_at, updated_at`.
A unique constraint on *(event, date, section, row, seat)* prevents listing the same seat twice. `SELECT ... FOR UPDATE` prevents two buyers from purchasing the same seat at the same time.

Example:
```bash
curl -X POST http://<IP>/tickets -H "Content-Type: application/json" -H "X-API-Key: $API_KEY" \
  -d '{"event_name":"Bangkok United vs Buriram United","sport":"Football","venue":"Thammasat Stadium",
       "event_date":"2027-01-17T19:00:00+07:00","section":"A","seat_row":"12","seat_number":7,"price":850}'
```

## 4. Repository layout

```
app/                    FastAPI application (config, db, models, schemas, main)
tests/test_api.py       Unit tests (pytest, SQLite) - also run by GitHub Actions
Dockerfile              API image (python:3.12-slim, non-root, healthcheck)
docker-compose.yml      api + db services, private network, named volume, restart policies
.env.example            Config template - real .env is generated on the server and git-ignored
requirements*.txt       Pinned dependencies
scripts/
  ec2-user-data.sh      EC2 bootstrap: Docker, Compose, git
  build-and-push.sh     Create ECR repo, build image, push to ECR
  deploy.sh             Generate secrets, pull from ECR, start stack, wait for health
  seed.sh               Demo data
  test-api.sh           Functional CRUD test         -> evidence/01-*.log
  test-persistence.sh   Data persistence test         -> evidence/02-*.log
  test-security.sh      Security test                 -> evidence/03-*.log
  verify-ticket.sh      Check after EC2 reboot        -> evidence/04-*.log
  test-failure-recovery.sh  Crash / DB outage tests   -> evidence/05-*.log
  run-all-tests.sh      Runs all of the above
  cleanup.sh            Tear everything down
docs/                   Architecture diagram, testing evidence (logs + screenshots)
```

## 5. Run locally (optional)

```bash
cp .env.example .env               # then edit POSTGRES_PASSWORD and API_KEY
docker compose up -d --build
open http://localhost/docs
pip install -r requirements-dev.txt && pytest -q     # unit tests
```

## 6. Deploy to AWS (Learner Lab), step by step

> Region: **us-east-1 (N. Virginia)**. Time needed: about 20 minutes.

**Step 0: push this repo to GitHub** (public) and **Start Lab** in AWS Academy Learner Lab. Wait for the green dot, then click **AWS** to open the console.
Download the SSH key: **AWS Details → Download PEM** (`labsuser.pem`), then `chmod 400 labsuser.pem`.

**Step 1: launch the EC2 instance** (EC2 → Instances → *Launch instances*)

| Setting | Value |
|---|---|
| Name | `ticketing-server` |
| AMI | **Amazon Linux 2023** (64-bit **x86**) |
| Instance type | `t3.micro` (or `t2.micro`) |
| Key pair | `vockey` |
| Network settings → Edit | default VPC, a public subnet, **Auto-assign public IP: Enable** |
| Security group | *Create* `ticketing-sg`: **SSH 22 → My IP**, **HTTP 80 → Anywhere 0.0.0.0/0** |
| Storage | 8–20 GiB **gp3** |
| Advanced details → IAM instance profile | **`LabInstanceProfile`** |
| Advanced details → User data | paste the contents of `scripts/ec2-user-data.sh` |

Click **Launch**. Wait about 3 minutes until status checks pass, then copy the **Public IPv4 address**.

**Step 2: connect and check the bootstrap**
```bash
ssh -i labsuser.pem ec2-user@<PUBLIC_IP>
cat /var/log/ticketing-bootstrap.done && docker --version && docker compose version
```
(If `docker` says *permission denied*, run `exit` and SSH in again so the `docker` group applies.)

**Step 3: get the code, build, and push to ECR**
```bash
git clone https://github.com/<your-user>/sports-ticketing-aws.git
cd sports-ticketing-aws
./scripts/build-and-push.sh        # creates ECR repo, builds, pushes :<git-sha> and :latest
```

**Step 4: deploy**
```bash
./scripts/deploy.sh                # generates .env secrets, pulls image FROM ECR, starts api + db
./scripts/seed.sh                  # optional demo data
docker compose ps
```
Open `http://<PUBLIC_IP>/docs`. Your API key: `grep API_KEY .env` (keep it out of screenshots).

**Redeploy after a code change:** `git pull && ./scripts/build-and-push.sh && ./scripts/deploy.sh`

> **Learner Lab notes:** a lab session lasts 4 hours. When it ends, the instance stops. After the next *Start Lab*, start the instance again. Docker and both containers come back on their own, but the **public IP changes** (use the new one, or attach an Elastic IP).

## 7. Testing

Run on the EC2 instance (`cd sports-ticketing-aws`):

```bash
./scripts/run-all-tests.sh          # functional + persistence + security + failure/recovery
sudo reboot                         # then SSH back in:
cd sports-ticketing-aws && ./scripts/verify-ticket.sh
```
Run the network part of the security test **from your laptop** (Git Bash / WSL / macOS / Linux):
```bash
BASE_URL=http://<PUBLIC_IP> API_KEY=<key> ./scripts/test-security.sh
```
Every script prints `[PASS]/[FAIL]` lines and saves a timestamped log in `evidence/`.
The results and screenshots are collected in **[docs/TESTING_EVIDENCE.md](docs/TESTING_EVIDENCE.md)**.

| Area | What is tested | Script |
|---|---|---|
| Functional | Create, read, list + filter, update, purchase, double purchase (409), duplicate seat (409), delete, 404 | `test-api.sh` |
| Persistence | Data survives `restart api`, `restart db`, `compose down` + `up` (containers deleted), EC2 reboot | `test-persistence.sh`, `verify-ticket.sh` |
| Security | 401 without or with a wrong key, 422 validation, mass-assignment blocked, SQL injection harmless, ports 5432/8000 closed, non-root container, no secrets in git, IAM role instead of keys | `test-security.sh` |
| Failure / recovery | API process killed → auto-restart; DB stopped → API returns 503 (no crash) → auto-recovers; EC2 reboot → stack self-starts | `test-failure-recovery.sh` |

## 8. Security measures (summary)

* Only port 80 is public. SSH is limited to my IP. The DB is not published at all.
* Writes need `X-API-Key` (compared in constant time). The key is random and generated at deploy time.
* Secrets live only in `.env` on the server (`chmod 600`, git-ignored). `.env.example` has placeholders.
* No AWS access keys anywhere: the instance uses the IAM instance profile with temporary credentials.
* Pydantic validation with `extra="forbid"` (blocks mass assignment). The ORM uses bound parameters (no SQL injection).
* The container runs as non-root uid 10001 from a slim base image. ECR **scan on push** checks the image for CVEs.
* DB errors become a clean `503` with no stack traces or internals leaked.

## 9. Design decisions and trade-offs

| Decision | Why | Trade-off / what I'd do in production |
|---|---|---|
| **EC2 + Docker Compose** instead of ECS/Fargate or EKS | Simple, cheap, full control, fits Learner Lab; easy to show in the console | Single instance = single point of failure; no auto-scaling. Production: ECS on Fargate behind an ALB across 2 AZs |
| **PostgreSQL in a container** instead of Amazon RDS | Meets "two services, one host", no extra cost, starts in seconds | I manage backups/patching myself; data is tied to one EBS volume. Production: RDS Multi-AZ with automated backups |
| **ECR** instead of Docker Hub | Private, in-region (fast pulls), IAM-based auth, built-in vulnerability scanning | AWS-specific |
| **Named volume on EBS** | Data survives container restarts/recreation and reboots | Lost if the instance is *terminated* with the volume. Production: EBS snapshots / RDS |
| **API key** for writes | Simple and enough for a demo/admin API | No per-user identity. Production: Amazon Cognito / JWT, HTTPS via ALB + ACM certificate |
| **HTTP on port 80** | Learner Lab has no domain/certificate | Traffic is not encrypted. Production: HTTPS (ALB + ACM) |
| **Default VPC, public subnet** | Fast to set up | Production: custom VPC, app in private subnets behind an ALB |
| **Docker restart policies + healthchecks** | Automatic recovery from process crashes and reboots with no extra services | Does not cover instance or AZ failure; production would add an Auto Scaling group or ECS service |

## 10. Cleanup (after evidence + video are recorded)

On the instance:
```bash
./scripts/cleanup.sh --yes          # stops containers, deletes the data volume and the ECR repository
```
In the AWS Console:
1. **EC2 → Instances** → `ticketing-server` → *Instance state* → **Terminate**
2. **EC2 → Security Groups** → delete `ticketing-sg`
3. **EC2 → Elastic IPs** → release (if you allocated one)
4. **ECR** → confirm `sports-ticketing-api` is gone
5. Learner Lab → **End Lab**

## 11. Known limitations / future work
HTTPS, user accounts (Cognito), multi-AZ (ALB + ECS/Fargate + RDS), CloudWatch Logs agent and alarms, CI/CD that builds and pushes to ECR automatically, seat-map and payment integration.
