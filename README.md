# Alderbrook Results Portal

A demo university exam results site, with two independent CI/CD pipelines: Jenkins and GitHub Actions.

| Module | What it does |
| --- | --- |
| Student results | Log in with a student ID and PIN; see only your own marks, credit-weighted average and class |
| Results day | Marks stay hidden until the release time, unless the exams office releases or holds them |
| Exams office | Upload marks from a checked CSV, control the release, see module averages |

All students and marks are made up. Never enter real records.

**Built with:** Python 3.13, Flask, Docker, Jenkins, GitHub Actions, nginx, an Azure virtual machine.

## Run it

```bash
python3 -m venv .venv
source .venv/bin/activate
pip install -r requirements-dev.txt
python -m pytest
SECRET_KEY=dev STAFF_PASSWORD=office flask --app app run --port 8000
```

Open http://localhost:8000. Demo student: `S1001`, PIN `4821`. The exams office password is the `STAFF_PASSWORD` you set.

| Setting | Meaning | Default |
| --- | --- | --- |
| `SECRET_KEY` | Signs login cookies | Required |
| `STAFF_PASSWORD` | Exams office password | Required |
| `RESULTS_RELEASE` | Release time, UK local time | `2027-01-20T09:00` |
| `STATE_URL` | Blob address with SAS token, shared by all servers. Secret | unset |
| `STATE_FILE` | Local file used when `STATE_URL` is unset | `portal-state.json` |
| `SERVER_LABEL` | Name shown as the answering server | hostname |
| `COOKIE_SECURE` | `1` sends login cookies over HTTPS only | off |

## Deployment targets

Both pipelines test the app, build the image and push it to Docker Hub. Then they deploy to one of two targets:

- **Practice (default, not Azure):** two portal servers and a load balancer in local Docker. Jenkins runs them in the Codespace; GitHub Actions runs them briefly on its own runner to check the release.
- **Azure:** the same two servers and load balancer on a Linux virtual machine, with a public address.

### Set up Azure

In [Azure Cloud Shell](https://shell.azure.com) (Bash), on an empty subscription:

```bash
git clone https://github.com/HamzaConcepts/results-portal.git && cd results-portal && bash azure/setup.sh
```

The script finds a region and size the account may use, creates the machine, and prints what each pipeline needs. GitHub Actions deploys to Azure once its three variables exist. In Jenkins, choose **Build with Parameters** and `azure`.

- Roll back: run the **Rollback (Azure)** workflow with an older image tag.
- Delete everything and stop the cost: `az group delete -n rg-results-portal --yes`

### Practice servers

To deploy or roll back the practice servers by hand: `bash scripts/deploy-practice.sh hamzaasif684/results-portal:<tag>`

## Layout

- `app/`: the website; `grading.py`, `marks.py` and `release.py` hold the rules
- `tests/`: automated tests
- `Jenkinsfile`, `jenkins/`: pipeline 1 and a local Jenkins server
- `.github/workflows/`: pipeline 2, plus a manual rollback
- `scripts/`: the deploy scripts both pipelines share
- `practice/`: load balancer settings, and made-up passwords for the practice servers
- `azure/`: one-time setup, run in Azure Cloud Shell
- `.devcontainer/`: a GitHub Codespace with Docker and the Azure CLI ready
