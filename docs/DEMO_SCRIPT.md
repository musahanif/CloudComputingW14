# Demo Video Script (target 4:00, hard limit 3–5 min)

**Before recording:** stack deployed and seeded, Swagger open and authorized, AWS console tabs open
(EC2 instance, Security Group, ECR repo), SSH terminal open in `~/sports-ticketing-aws`. Use a large font size.
**Hide the API key**: paste it into Swagger's *Authorize* dialog before you start recording.

| Time | Show | Say (roughly) |
|---|---|---|
| 0:00–0:20 | README title / diagram | "This is my sports ticketing API, built for Track B: EC2, Docker and ECR. Fans can browse seats for matches and buy one. Admins manage the inventory." |
| 0:20–1:10 | `docs/architecture.png` | Walk the numbered flow: request → IGW → Security Group port 80 → API container → private Docker network → PostgreSQL → EBS volume. "The DB port is never published. Only the API can reach it." Then IAM: "The instance gets temporary credentials through LabInstanceProfile, so there are no access keys anywhere." |
| 1:10–1:50 | AWS Console | EC2 instance (type, IAM role, public IP) → Security Group inbound rules → ECR repo with image tags and scan on push. |
| 1:50–3:00 | Swagger `/docs` | `GET /tickets?sport=football` → `POST /tickets` (create seat) → `PUT` change price → `POST /purchase` → buy again shows **409** → `DELETE` → `GET` shows 404. Then click *Logout* in Authorize and try `POST` → **401**. |
| 3:00–3:40 | Terminal | `docker compose ps` (both healthy). Run `./scripts/test-failure-recovery.sh`. Narrate: "I kill the API process and Docker restarts it in about 2 seconds. I stop the database and the API returns a clean 503 instead of crashing. When the DB is back, the data is still there." (You can speed up this clip in editing.) |
| 3:40–4:20 | README trade-offs table | "Why EC2 + Compose rather than ECS/Fargate: simple and cheap, but a single point of failure. Why Postgres in a container rather than RDS: one host, no extra cost, but I own backups. In production I'd use an ALB, ECS on Fargate across two AZs, RDS Multi-AZ, and HTTPS." |
| 4:20–4:30 | – | "Cleanup steps are in the README; all resources are torn down after recording." |

Tips: record in 2–3 short takes and join them. Set the YouTube or Drive link to **public / anyone with the link**.
