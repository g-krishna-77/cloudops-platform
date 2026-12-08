# Cloud Operations and Reliability Platform

A production-style AWS platform for a small web service, built to show the work cloud and operations teams do every day: highly available infrastructure as code, automated deploys with rollback, monitoring and alerting tied to an SLO, failure drills, backup and restore, and written runbooks and incident reports.

The workload is **OpsTrack**, a small incident-tracking API. The app is kept simple on purpose. The project is about everything around it.

```mermaid
flowchart LR
  user([Users]) --> alb[Application Load Balancer<br/>2 AZs]
  subgraph vpc[VPC 10.20.0.0/16]
    alb --> a1[EC2 app server<br/>AZ a]
    alb --> a2[EC2 app server<br/>AZ b]
    a1 & a2 --> rds[(RDS PostgreSQL<br/>private subnets, encrypted)]
  end
  asg[Auto Scaling group<br/>self-healing, CPU scaling] -.manages.- a1 & a2
  a1 & a2 -.logs, metrics.-> cw[CloudWatch<br/>dashboard, alarms, Logs Insights]
  cw --> sns[SNS email] --> you([On-call])
  gh[GitHub Actions] -- OIDC, no keys --> ecr[ECR image registry]
  gh -- set image tag, rolling refresh --> asg
  sm[Secrets Manager<br/>DB password] -.read at boot.-> a1 & a2
```

## What it demonstrates

| Area | What is built | Where |
|---|---|---|
| Networking | VPC across 2 AZs, public / app / database subnet tiers, security groups that only allow load balancer -> app -> database | `infra/terraform/network.tf` |
| High availability | Load balancer + Auto Scaling group replaces failed servers; CPU-based scaling; optional Multi-AZ database | `compute.tf`, `load_balancer.tf` |
| Security | No SSH (Session Manager instead), IMDSv2 enforced and unreachable from containers, encrypted disks and database, passwords generated and kept in Secrets Manager, app uses a data-only database login (admin login only for setup), GitHub deploys through OIDC (no stored AWS keys), least-privilege IAM, non-root read-only container without pip, hash-locked dependencies, image scanning | `iam.tf`, `github_oidc.tf`, `app/opsapp/provision.py`, `app/Dockerfile` |
| Infrastructure as code | Everything in Terraform, plus offline plan tests with a mocked AWS provider | `infra/terraform`, `infra/terraform/tests` |
| CI/CD | Lint, tests, image build, vulnerability scan, Terraform checks; deploy by rolling refresh guarded by alarms, with automatic rollback that triggers within minutes when new servers fail to start | `.github/workflows`, `scripts/deploy.sh` |
| Monitoring | CloudWatch dashboard, 14 alarms designed so one incident sends one page (composite "service critical" alarm, suppressed while the database alarm explains it), in-app database watchdog, JSON log metric filters, saved Logs Insights queries, budget alerts. Locally: Prometheus, Alertmanager, Grafana, SLO burn-rate alerts with unit tests | `monitoring.tf`, `monitoring/` |
| Reliability practice | 5 local and 6 AWS failure drills that measure time to detect and recover; backup and restore drills; runbooks; incident report template and a worked example | `drills/`, `docs/` |

## Repository layout

```
app/                    OpsTrack service (Flask, SQLAlchemy, Prometheus metrics) and its tests
infra/terraform/        All AWS infrastructure, plus offline plan tests
.github/workflows/      CI (ci.yml) and deploy with rollback (deploy.yml)
scripts/deploy.sh       Rolling deploy + automatic rollback, and its offline tests
monitoring/             Prometheus rules and alert unit tests, Alertmanager, Grafana dashboard
drills/local/           Failure drills against the local stack
drills/aws/             Failure drills against the AWS deployment
tools/loadgen.py        Traffic generator for demos and drills
docs/                   Setup guide, architecture decisions, monitoring guide, runbooks, incidents, interview prep
```

## Quick start (local, free, about 5 minutes)

Needs Docker with Compose. Works on Linux, macOS and Windows (WSL2).

```bash
docker compose up -d --build
docker compose --profile load up -d loadgen     # background traffic
```

| Open | For |
|---|---|
| http://localhost:8000 | The app (status page). API at `/api/incidents` |
| http://localhost:3000 | Grafana, dashboard "Service overview" (log in as `admin` / `change-me-locally` to edit) |
| http://localhost:9090/alerts | Prometheus alerts |
| `docker compose logs -f alert-sink` | The notifications an on-call engineer would receive |

Then break it:

```bash
bash drills/local/01-database-outage.sh
bash drills/local/02-error-spike.sh
bash drills/local/03-latency.sh
bash drills/local/04-app-crash.sh
bash drills/local/05-backup-restore.sh
```

Each drill prints a timeline with time to detect and time to recover. Write up at least two of them using `docs/incidents/TEMPLATE.md`.

Stop everything with `docker compose --profile load down` (add `-v` to delete the data).

## Deploy to AWS

Follow **[docs/SETUP_AWS.md](docs/SETUP_AWS.md)**. In short:

1. Create a billing budget, install tools, configure the AWS CLI.
2. `terraform apply` with `bootstrap = true` (builds everything except servers).
3. Push the repo to GitHub, set the variables Terraform prints, run the Deploy workflow once.
4. Set `bootstrap = false`, `terraform apply` again: two servers start behind the load balancer.
5. Run the AWS drills, take screenshots, then **`terraform destroy`** when you are done for the day.

**Cost:** roughly USD 2 per day while running (load balancer, 2 small servers, small database, public IPs), about USD 60 per month if left on. New AWS accounts get USD 100-200 in Free Tier credits. Prices vary by region and change, so check the [AWS Pricing Calculator](https://calculator.aws/). Turning on the NAT gateway or Multi-AZ database adds more. **Destroy when not practising.**

## Tests

```bash
cd app && pip install --require-hashes -r requirements-dev.lock && pytest  # 23 app tests
cd infra/terraform && terraform init -backend=false && terraform test      # 9 plan tests, no AWS needed
cd monitoring/prometheus && promtool test rules tests/alerts_test.yml      # 10 alert rule tests
bash scripts/tests/deploy_test.sh                                          # 17 deploy and rollback checks
```

CI runs all of these on every push.

## Documentation

- [AWS setup, step by step](docs/SETUP_AWS.md)
- [Architecture and design decisions](docs/ARCHITECTURE.md)
- [Monitoring, alerts and SLOs](docs/MONITORING.md)
- [Runbooks](docs/runbooks/)
- [Incident reports](docs/incidents/)
- [Interview preparation](docs/INTERVIEW_PREP.md)

## Known limits and next steps

These are deliberate trade-offs for a low-cost portfolio project; each is a good interview talking point.

- One NAT gateway (when enabled), not one per AZ.
- Locally, the PostgreSQL metrics exporter logs in as the admin user. Next: a monitoring-only login (`pg_monitor` role).
- HTTP only unless you add a domain and ACM certificate (`certificate_arn`).
- Terraform runs from a laptop. Next: a plan-on-pull-request workflow with remote S3 state.
- No WAF, no ALB access logs, no cross-region backups.
- At larger scale: containers on ECS Fargate or EKS instead of Docker on EC2, blue/green deploys, read replicas.

## License

MIT
