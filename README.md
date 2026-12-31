# Alderbrook Results Portal

A demo university exam results site, deployed to an Azure VM Scale Set by two independent pipelines: Jenkins and GitHub Actions.

| Module | What it does |
| --- | --- |
| Student results | Log in with a student ID and PIN; see only your own marks, credit-weighted average and class |
| Results day | Marks stay hidden until the release time, unless the exams office releases or holds them |
| Exams office | Upload marks from a checked CSV, control the release, see module averages |

All students and marks are made up. Never enter real records.

**Built with:** Python 3.13, Flask, Docker, Jenkins, GitHub Actions, Azure VM Scale Set, Azure Load Balancer, Azure Blob Storage.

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

## Layout

- `app/`: the website; `grading.py`, `marks.py` and `release.py` hold the rules
- `tests/`: automated tests
- `Jenkinsfile`, `jenkins/`: pipeline 1 and a local Jenkins server
- `.github/workflows/`: pipeline 2
- `scripts/deploy.sh`: the deploy and health check both pipelines share
- `azure/`: one-time setup that prepares the servers, shared storage and pipeline sign-ins
- `.devcontainer/`: a GitHub Codespace with Docker and the Azure CLI ready
