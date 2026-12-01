# Lab guide: CI/CD to ECS with GitHub OIDC (no stored keys)

**Scenario:** Lakeview's developers deploy by hand with an access key someone made two years ago. Security wants that key gone. You build a pipeline where every pull request is tested and scanned, `main` deploys only after an approval, and AWS credentials exist for one hour at a time, issued to this repo only.

**Four parts, 35 to 45 minutes each. Cost:** the platform from [aws-app-platform](https://github.com/jasonroland-tech/aws-app-platform) runs about $0.30 an hour while it's up with the database; ECR storage is pennies. Destroy the platform at the end of each session (Part 4 makes that automatic).

📸 = screenshot for the README. Redact account IDs.

## Before you start

- [ ] [aws-landing-zone](https://github.com/jasonroland-tech/aws-landing-zone) and [aws-app-platform](https://github.com/jasonroland-tech/aws-app-platform) finished (the platform can be destroyed; you'll bring it back in Part 2).
- [ ] `aws sso login --profile lakeview-dev && export AWS_PROFILE=lakeview-dev`
- [ ] Python 3.12 (`python3 --version`). Docker Desktop is optional; GitHub builds the image either way.

## Part 1: The app and the trust (35 min)

**1. Run the tests locally.**
```bash
cd app
python3 -m venv .venv && source .venv/bin/activate
pip install -r requirements-dev.txt
pytest -q                       # 5 passed
flask --app app run --port 8080 # open http://localhost:8080, then Ctrl+C
deactivate && cd ..
```
Read [`app.py`](app/app.py): `/db` connects with a password from an environment variable and never echoes connection errors, which can leak hostnames.

**2. Create the registry and the trust.**
```bash
cd infra
terraform init -backend-config="bucket=lakeview-tfstate-$(aws sts get-caller-identity --query Account --output text)"
terraform apply
```
**What you built:**
| Piece | Why |
| --- | --- |
| ECR repo, immutable tags, scan on push | A tag always means one exact image; vulnerabilities are flagged as images arrive |
| OIDC provider for GitHub | AWS trusts GitHub's signed identity tokens instead of a stored key |
| Role trust: `repo:jasonroland-tech/aws-cicd-oidc:environment:dev` | Only this repo, only a job in the approved `dev` environment. Forks and pull requests get nothing |
| Role permissions | Push to one ECR repo, update one ECS service, pass only its two roles. Nothing else |

📸 IAM > Roles > `github-deploy-patient-portal` > **Trust relationships**. This is the screenshot interviewers care about.

## Part 2: Pull request to production (40 min)

**3. Bring the platform back with the database.** In `aws-app-platform/envs/dev`:
```bash
terraform apply      # deploy_app = true, deploy_database = true in terraform.tfvars
terraform output app_url
```

**4. Configure the repo on GitHub.** Repo > Settings:
- **Environments** > New environment `dev` > **Required reviewers**: you. Deployment branches: **Selected branches**, `main` only.
- **Secrets and variables > Actions > Variables** (not secrets, none of this is secret):
  - `AWS_DEPLOY_ROLE_ARN` = `terraform output -raw deploy_role_arn`
  - `APP_URL` = the app URL from step 3

There are **no AWS secrets** in the repo settings. 📸 the empty Secrets tab.

**5. Open a pull request.**
```bash
git checkout -b welcome-message
```
Change `SERVICE = "lakeview-patient-portal"` in `app/app.py` to anything you like, update the matching test, commit, push, open a PR. The **ci** workflow runs tests, builds the image and scans it with Trivy. It has no AWS access at all. 📸 the green checks on the PR.

**6. Merge and approve.** Merging starts **deploy**, which pauses for your approval (📸 the "Review deployments" screen). Approve. The job:
1. gets 1 hour credentials through OIDC,
2. pushes the image tagged with the commit,
3. copies the live task definition (keeping Terraform's DB settings and secret),
4. swaps in the new image,
5. deploys, waits for healthy, and checks the site is serving the new commit.

Open `APP_URL/` (the version is your commit SHA) and `APP_URL/db` (`"database": "connected"`). 📸 both.

**7. Find the receipt.** CloudTrail > Event history > **AssumeRoleWithWebIdentity**. The event shows the GitHub repo and environment that asked for credentials. 📸

## Part 3: Break it on purpose (35 min)

**8. Ship a bad release.** In `app/Dockerfile`, change `0.0.0.0:8080` to `0.0.0.0:9090`, merge to main, approve.
The new tasks never pass health checks. ECS's **deployment circuit breaker** stops the rollout and **rolls back** to the last good version. The site stays up the whole time (run the curl loop from the platform lab to watch). The smoke test fails the job, because the live version isn't the new commit. 📸 the ECS service Events tab showing the rollback, and the red deploy job.

**9. Fix forward.** Revert the port, merge, approve. Green.

**10. Prove the trust is tight.** Run deploy from a branch (Actions > deploy > Run workflow > pick `welcome-message`). The environment's branch rule blocks it; and if it didn't, AWS would reject the token anyway, because the trust policy only accepts the `dev` environment.

**11. Clean up.** In `aws-app-platform/envs/dev`: `terraform destroy`. Keep `infra/` (ECR and the role cost nothing idle). Part 4 rebuilds the platform through a pipeline, so it can stay destroyed.

## Part 4: Infrastructure through a pipeline (45 min)

Parts 1 to 3 put the **app** on a pipeline. Terraform still runs from your laptop. On a real team it doesn't: a pull request shows the plan, someone approves, and the pipeline applies, so no laptop holds production credentials. This part uses the GitHub OIDC provider you created in Part 1, and the workflows already in the [aws-app-platform](https://github.com/jasonroland-tech/aws-app-platform) repo (`.github/workflows/terraform-pipeline.yml` and `nightly-teardown.yml`). **Every step here happens in the aws-app-platform repo.**

**12. Create the pipeline roles.** In `aws-app-platform/bootstrap`:
```bash
terraform apply -var enable_pipeline_roles=true
terraform output
```
| Role | Who can use it | Can do |
| --- | --- | --- |
| `github-terraform-plan-app-platform` | Any pull request in aws-app-platform | Read everything, write only the state lock. It can't change anything |
| `github-terraform-apply-app-platform` | Jobs in the `dev` environment (your approval) or `dev-teardown` | Build VPCs, ECS, RDS; IAM limited to `lakeview-dev-*` roles, so it can't give itself more power |

**13. Configure the aws-app-platform repo.** Settings > Environments: `dev` (required reviewer: you, branch `main` only) and `dev-teardown` (no reviewer, branch `main` only). Settings > Secrets and variables > Actions > **Variables**:
| Variable | Value |
| --- | --- |
| `TF_PLAN_ROLE_ARN`, `TF_APPLY_ROLE_ARN` | from `terraform output` |
| `TF_STATE_BUCKET` | `lakeview-tfstate-<dev account id>` |
| `DEPLOY_APP`, `DEPLOY_DATABASE` | `true`, `true` (these replace your local terraform.tfvars) |
| `DOMAIN_NAME` | leave empty unless you own a Route 53 domain |
| `PRODUCTION_LIKE` | optional; leave unset for `true` (AWS Lab 6 shows when to set it to `false`) |
| `NIGHTLY_TEARDOWN` | `true` to destroy dev every night at 11 PM Central |

**14. Build the platform from the pipeline.** Actions > **terraform-pipeline** > Run workflow on `main` > approve. The whole platform builds from code in about 15 minutes, with no laptop involved. 📸 the approval and the green run.

**15. Change infrastructure the team way.** Branch, then in `envs/dev/app.tf` change the app log group's `retention_in_days` from `14` to `30`. Push and open a PR. The pipeline plans with the **read only** role and posts it as a comment: **1 to change**. 📸 the PR comment.
*Why not change desired_count?* Terraform ignores it after creation because this project's deploy pipeline and auto scaling own it. Knowing which tool owns which setting is a good interview story.

**16. Merge and approve.** The apply job waits for your approval, then plans again and applies. 📸 the approval and the green run.

**17. Let it tear itself down.** With `NIGHTLY_TEARDOWN = true`, the platform is destroyed every night and costs nothing; Step 14 brings it back. To end the session now: Actions > **nightly-teardown** > Run workflow. If you later run [aws-observability-dr](https://github.com/jasonroland-tech/aws-observability-dr), destroy it before teardown nights; it reads the platform's resources.

## Interview talking points

- **"How do you handle CI credentials?"** OIDC: no stored keys, 1 hour sessions, a trust policy scoped to one repo and one approved environment.
- **"What stops a bad deploy?"** Tests and an image scan on every PR, approval before prod, health checks, circuit breaker rollback, and a smoke test that checks the live version.
- **"How does infrastructure change in your setup?"** Pull request → plan posted by a read only role → review → approval → apply with a scoped role through OIDC. No laptop credentials, no keys, every change in Git history.
- **"How do you control dev costs?"** Dev tears itself down every night and rebuilds from code with one approved run.
- **"Why copy the live task definition?"** Terraform owns the infrastructure settings (env vars, secrets, roles); the pipeline owns only the image. Neither overwrites the other.
