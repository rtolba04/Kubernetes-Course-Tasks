# Task Session 5: Health Checks, Zero-Downtime Releases & GitOps with Argo CD

## Description

The Task 3 Helm chart is taken to production:

- **Probes:** `startupProbe`, `livenessProbe` and `readinessProbe` on the app and on both MySQL servers. The app readiness probe uses the new `/ready` endpoint (checks both MySQL servers).
- **Zero-downtime release:** rolling update with `maxSurge: 1` and `maxUnavailable: 0`, a `preStop` sleep and a 30 s grace period.
- **PodDisruptionBudget** `webapp-api` (`minAvailable: 1`), then a node is drained without taking the app down.
- **GitOps:** the chart lives in the GitHub repository [`webapp-gitops`](https://github.com/rtolba04/webapp-gitops) and **Argo CD** deploys it. A change in Git is a release, a manual change is reverted (self-heal), and `git revert` is the rollback.
- The new app image `webapp-api:task5` is released through Git while a client keeps calling the app.

## Architecture

![Session 5 architecture](images/architecture.png)

`git push` → GitHub repo `webapp-gitops` → Argo CD (namespace `argocd`) renders the chart with `environments/dev/values.yaml` and applies it to `webapp-stack` → Ingress → `webapp-api` (2 Pods, readiness `/ready`) → `mysql-write` / `mysql-read`.

## What was done

| Step | Action | File |
|---|---|---|
| 1 | Started minikube and checked the Task 3 release | - |
| 2 | Built `webapp-api:task5` and loaded it into minikube (the `task3` images are kept) | - |
| 3 | Added `startupProbe`, `livenessProbe` and `readinessProbe` to `webapp-api` (readiness path is the value `app.readinessPath`) and to `mysql-write` / `mysql-read` | `charts/webapp-stack/templates/webapp.yaml`, `mysql-write.yaml`, `mysql-read.yaml`, `values.yaml` |
| 4 | Rolling update (`maxSurge: 1`, `maxUnavailable: 0`), `terminationGracePeriodSeconds: 30`, `preStop` `sleep 5`, `APP_VERSION` from the image tag | `charts/webapp-stack/templates/webapp.yaml` |
| 5 | Added the PodDisruptionBudget `webapp-api` (`app.pdb.minAvailable: 1`); checked with `helm lint` and `helm template` | `charts/webapp-stack/templates/pdb.yaml` |
| 6 | Created the public repo `webapp-gitops` (`charts/`, `environments/dev/`, `argocd/`); dev starts on `task3` | `environments/dev/values.yaml` |
| 7 | Removed the Task 3 Helm release (the MySQL data folder stays on `minikube-m02`) | - |
| 8 | Installed Argo CD with Helm (chart `10.20.12`, namespace `argocd`) | - |
| 9 | Created the Argo CD Application `webapp` (repo `webapp-gitops`, `main`, `charts/webapp-stack`, dev values, automated sync with `prune` and `selfHeal`); the app came up on `task3` with the old MySQL data | `argocd/application.yaml` |
| 10 | Released `task5` through Git: set `tag: task5` and `readinessPath: /ready` in `environments/dev/values.yaml`, pushed, and refreshed Argo CD, while `loop.ps1` called the app every 0.5 s (no failed call) | `environments/dev/values.yaml`, `loop.ps1` |
| 11 | Self-heal: `kubectl scale deploy webapp-api --replicas=5` was reverted to 2 by Argo CD within seconds | - |
| 12 | Rolled back with `git revert` (the app returned to `task3`), then reverted the revert (back on `task5`); the loop saw no failed call | - |
| 13 | Drained `minikube-m03` (`kubectl drain --ignore-daemonsets --delete-emptydir-data`): the app Pod moved to another node without a failed call, then `kubectl uncordon` | - |

## Verification

- 1: Argo CD Pods (all `Running`)

![Argo CD Pods](image.png)

- 2: Application (`Synced`, `Healthy`)

![Application](verify-02-application.png)

- 3: No Helm release (`helm list` is empty, Argo CD owns the objects)

![No Helm release](verify-03-helm-list.png)

- Argo CD UI (`webapp`: `Healthy` and `Synced`)

![Argo CD UI](argocd-ui.png)

- 4: App probes (readiness `/ready`, liveness `/health`)

![App probes](verify-04-app-probes.png)

- 5: MySQL probes (`Liveness`, `Readiness`, `Startup`, all `exec`)

![MySQL probes](verify-05-mysql-probes.png)

- 6: Rollout settings (`maxSurge` 1, `maxUnavailable` 0)

![Rollout settings](verify-06-rollout.png)

- 7: preStop (`["sleep","5"]`)

![preStop](verify-07-prestop.png)

- 8: Ready endpoint (`{"status":"ready"}`)

![Ready endpoint](verify-08-ready.png)

- 9: Version (`"version":"task5"`)

![Version](verify-09-version.png)

- 10: Zero downtime (the loop during the release: `task3` lines, then `task5` lines, no `FAILED`)

![Loop during the release](verify-10-loop.png)

![Loop summary: 136 task3, 431 task5, no FAILED](verify-10-summary.png)

- 11: Self-heal (`kubectl scale` to 5 gives `2/5`, Argo CD puts it back to `2/2`; the events show `from 2 to 5` and `from 5 to 2`)

![Self-heal](verify-11-selfheal.png)

- 12: Rollback in Git (the release commit, its `Revert "..."` commit and the `Reapply "..."` commit)

![git log](verify-12-git-log.png)

- 13: PodDisruptionBudget (`MIN AVAILABLE 1`, `ALLOWED DISRUPTIONS 1`)

![PodDisruptionBudget](verify-13-15-pdb-and-data.png)

- Drain of `minikube-m03` (the app Pod is evicted and recreated on another node)

![Drain](step13-drain.png)

![App Pods after the drain](step13-pods-after-drain.png)

- 14: Drain (after `uncordon`, all nodes `Ready`, none `SchedulingDisabled`)

![Nodes](verify-14-nodes.png)

- Loop summary after the drain (no `FAILED`)

![Loop summary](step13-loop-summary.png)

- 15: Data kept (the messages from Task 3 are still there, served by `mysql-read-...`)

![Data kept](verify-13-15-pdb-and-data.png)

## Files

- GitOps repository: https://github.com/rtolba04/webapp-gitops (`charts/`, `environments/dev/`, `argocd/`).
- [`gitops-files/`](gitops-files/): the chart files changed in this task (`Chart.yaml`, `values.yaml`, `templates/webapp.yaml`, `mysql-write.yaml`, `mysql-read.yaml`, the new `templates/pdb.yaml`), `environments/dev/values.yaml` and `argocd/application.yaml`.
- [`loop.ps1`](loop.ps1): the client that called the app every 0.5 s during the releases and the drain.

## Notes

- **Node out of memory:** after the drain, `minikube-m02` (all MySQL Pods) used 2.13 GiB of its 2.15 GiB limit and went `NotReady`, so the app answered 503. `minikube node stop minikube-m02` and `minikube node start minikube-m02` fixed it, and the MySQL data was kept. Checks #13 and #15 were taken again after that.
- **Windows PowerShell:** `kubectl` does not need an elevated (Administrator) window. "Admin" in this task is the `minikube` kubectl context.

- **GitHub CLI:** the repo was created and pushed with `gh repo create webapp-gitops --public --source . --remote origin --push`.
- **Separate repositories:** `webapp-gitops` is its own Git repository. It is not committed inside `Kubernetes Course Tasks`.
- **Argo CD chart:** pinned with `--version 10.20.12`. On Windows the initial admin password is decoded with `[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String(...))`.
- **MySQL data kept:** `helm uninstall` deleted the PV object, but the `hostPath` folder stayed, so MySQL found its data again.
- **Lab passwords:** the chart's Secret uses the Task 3 test passwords. Real projects use Sealed Secrets or External Secrets.
