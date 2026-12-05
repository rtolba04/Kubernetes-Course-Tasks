# Task Session 3 & 4: MySQL Read Replicas, RBAC, NetworkPolicy & Helm

## Description

The Task 2 stack (FastAPI app + MySQL) is extended on the same 3-node minikube cluster:

- MySQL is split into **`mysql-write`** (1 replica, writes) and **`mysql-read`** (2 replicas, reads). The read servers copy every change from the write server (GTID replication).
- New images with the tag **`task3`**. The app sends writes and reads to different Services, so the ConfigMap has new keys.
- The stack is deployed by a new cluster user **`dev-user`** (group `webapp-devs`) with rights only in `webapp-stack` (RBAC).
- A **NetworkPolicy** allows MySQL traffic (port 3306) only from the app and from the MySQL Pods.
- Everything is packaged as one **Helm chart** (`webapp-stack`) and installed as release `webapp`.

## Architecture

![Session 3 architecture](images/architecture.png)

`dev-user` runs `helm install` → RBAC decides what it may create → Browser → Ingress `webapp-ingress` → Service `webapp-api` → 2 app Pods → writes to Service `mysql-write` (source) and reads from Service `mysql-read` (2 replicas) → all MySQL Pods use `mysql-pvc` → `mysql-pv` (on `minikube-m02`), each in its own folder.

## What was done

| Step | Action | File |
|---|---|---|
| 1 | Deleted the Task 2 objects and the old MySQL data (Helm can't adopt objects it didn't create) | - |
| 2 | Built `webapp-api:task3` and `webapp-mysql:task3` and loaded them into minikube | - |
| 3 | Created the key and CSR for `dev-user` (CN=`dev-user`, O=`webapp-devs`), had the cluster CA sign it, saved the certificate | `dev-user-csr.yaml` |
| 4 | Created the Role `webapp-developer` + RoleBinding, and the ClusterRole `pv-manager` + ClusterRoleBinding | `rbac.yaml` |
| 5 | Added cluster `k8s-lab`, user `dev-user` and context `dev-user@k8s-lab` to the kubeconfig and switched to it | - |
| 6 | Updated the Secret (added `replication-password`) and the ConfigMap (`MYSQL_HOST` replaced by `MYSQL_WRITE_HOST` and `MYSQL_READ_HOST`); tested with `--dry-run=server`, not applied | `k8s/02-secret.yaml`, `k8s/03-configmap.yaml` |
| 7 | Created the PV `mysql-pv` (hostPath, 2Gi, pinned to `minikube-m02`) and the PVC `mysql-pvc`, shared by the 3 MySQL Pods | `k8s/04-pv-pvc.yaml` |
| 8 | Created the write server: Deployment + Service `mysql-write` (1 replica, `Recreate`, `MYSQL_ROLE=source`, `subPath: write`) | `k8s/05-mysql-write.yaml` |
| 9 | Created the read servers: Deployment + Service `mysql-read` (2 replicas, `MYSQL_ROLE=replica`, `POD_NAME`/`POD_IP` from the Downward API, `subPathExpr: read/$(POD_NAME)`) | `k8s/06-mysql-read.yaml` |
| 10 | Updated the app Deployment to `webapp-api:task3` (new addresses come from the ConfigMap via `envFrom`); Service and Ingress unchanged from Task 2 | `k8s/07-webapp.yaml`, `k8s/08-ingress.yaml` |
| 11 | Created the NetworkPolicy `mysql-allow-app`: port 3306 of the MySQL Pods is open only to `app: webapp-api` and `app: mysql` | `k8s/09-networkpolicy.yaml` |
| 12 | Created the Helm chart `webapp-stack` with `helm create`, deleted the sample templates, copied the 8 YAML files into `templates/` with `{{ .Values... }}` placeholders (no Namespace object), wrote `values.yaml`; checked with `helm lint` and `helm template` | `webapp-stack/` |
| 13 | Installed the chart as `dev-user`: `helm install webapp ./webapp-stack -n webapp-stack` (5 Pods running, the 3 MySQL Pods on `minikube-m02`) | - |
| 14 | Opened the app through the Ingress (admin port-forward), ran all 15 checks, then `helm upgrade --set app.replicaCount=3` and `helm rollback webapp 1` | - |

## Verification

- 1: Identity (user `dev-user`, group `webapp-devs`)

![Identity](image.png)

- 2: Rights inside the namespace (`yes`, `yes`)

![Rights inside](image-1.png)

- 3: No rights outside (`nodes` is Forbidden)

![Forbidden](image-2.png)

- 4: Release (`webapp`, `deployed`)

![Helm release](image-3.png)

- 5: Objects (3 Deployments, 3 Services, `mysql-pvc`, `mysql-secret`, `webapp-config`, `webapp-ingress`, `mysql-allow-app`)

![Objects](image-4.png)

- 6: Replicas and images (`webapp-api 2/2`, `mysql-write 1/1`, `mysql-read 2/2`, tag `task3`)

![Replicas and images](image-5.png)

- 7: Folders on `minikube-m02` (`read` and `write`, one folder per read Pod)

![Folders](image-11.png)

- 8: Replication (`Source_Host: mysql-write`, `Replica_IO_Running: Yes`, `Replica_SQL_Running: Yes`)

![Replica status](image-7.png)

- 9: Read-only replica (`ERROR 1290 ... --super-read-only`)

![Read-only replica](image-8.png)

- 10: App config (`MYSQL_WRITE_HOST` and `MYSQL_READ_HOST`, no `MYSQL_HOST`)

![App env](image-6.png)

- 11: App info (`"version": "task3"`, `write_db` `read_only: 0`, `read_db` `read_only: 1`)

![App info](image-14.png)

- 12: Write and read (`written_to: mysql-write-...`, then the message with `served_by: mysql-read-...`)

![Write and read](image-12.png)

- 13: App reaches MySQL (`connected`)

![App reaches MySQL](image-9.png)

- 14: Other Pods are blocked (`nettest` times out)

![Blocked by the NetworkPolicy](image-10.png)

- 15: Helm values (`--set app.replicaCount=3` gives `webapp-api 3/3`, revision 2)

![Helm upgrade](image-15.png)

- 15: Rollback (`helm rollback webapp 1` returns to `2/2`, revision 3 is `Rollback to 1`)

![Helm rollback](image-16.png)

## Notes

- **Windows and `chmod -x`:** same problem as Task 2. The MySQL image was built as `webapp-mysql:task3-raw`, then one extra layer ran `chmod -x /docker-entrypoint-initdb.d/01-setup.sh` (Dockerfile piped to `docker build -`) and the result was tagged `webapp-mysql:task3`.
- **openssl on Windows:** not on the PATH, so the one shipped with Git for Windows was used (`C:\Program Files\Git\usr\bin\openssl.exe`).
- **Private key:** `certs/` (key, CSR, certificate) is listed in `.gitignore` and never committed.
- **Helm files vs `kubectl apply`:** the files in `k8s/` were only tested with `kubectl apply --dry-run=server`. Helm creates the objects from `webapp-stack/templates/`, because Helm can't adopt objects it didn't create.
- **Replica restart:** a read Pod first logged `Can't connect to MySQL server on 'mysql-write:3306'`, then connected 10 seconds later and started GTID replication by itself.
- **Helm version:** Helm v4.1.4 was used. The commands are the same as in v3.
- **Lab passwords:** the passwords in `values.yaml` are for the lab only. Real projects keep them out of Git.
- **API server port:** with the Docker driver it changes at every `minikube start`. The `k8s-lab` cluster must then be refreshed with `kubectl config set-cluster k8s-lab --server=https://127.0.0.1:<new port>`.
