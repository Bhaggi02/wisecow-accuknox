# Wisecow: Containerization, Kubernetes, and Operations

This repository contains the Wisecow application, its Docker image build and Kubernetes deployment configuration, and two Linux health-check scripts.

## Problem Statement 1: Docker and Kubernetes

Build and run the image locally:

```bash
docker build -t wisecow:local .
docker run --rm -p 4499:4499 wisecow:local
```

The app listens on port `4499`. In Kubernetes, `K8s/service.yaml` exposes it inside the cluster, and `K8s/ingress.yaml` provides HTTPS at the ingress. The ingress terminates TLS; traffic from the ingress controller to the service remains HTTP inside the cluster.

### Kubernetes and TLS setup

Prerequisites: a Kubernetes cluster, the NGINX Ingress Controller, and a DNS name pointing to the ingress controller's external address.

1. Change `wisecow.example.com` in `K8s/ingress.yaml` to your DNS name.
2. Create the TLS secret in the same namespace as the Wisecow resources:

   ```bash
   kubectl create secret tls wisecow-tls \
     --cert=path/to/tls.crt \
     --key=path/to/tls.key
   ```

3. Install cert-manager, then update `change-me@example.com` in `K8s/cert-manager.yaml`, and apply the manifest:

   ```bash
   kubectl apply -f https://github.com/cert-manager/cert-manager/releases/latest/download/cert-manager.yaml
   # Wait until cert-manager pods are ready.
   kubectl apply -f K8s/cert-manager.yaml
   ```

4. Apply the application manifests:

   ```bash
   kubectl apply -f K8s/deployment.yaml \
     -f K8s/service.yaml \
     -f K8s/ingress.yaml
   ```

5. Visit `https://your-dns-name/`. cert-manager will issue and renew the TLS certificate automatically, and the Ingress redirects HTTP to HTTPS.

The TLS certificate and private key are deliberately not committed. For automated certificate renewal, use cert-manager with an issuer configured for your cluster.

### Continuous build, push, and deployment

The workflow at `.github/workflows/docker.yml` builds the image and publishes `ghcr.io/bhaggi02/wisecow:latest` plus a commit-specific tag to GitHub Container Registry (GHCR) when a commit reaches `main`. It also supports manual dispatch. The deployment job applies the Kubernetes manifests with the commit-specific image and waits for the rollout after a successful push.

To enable deployment, add a repository Actions secret named `KUBE_CONFIG` containing the kubeconfig YAML for the target cluster. If that secret is absent, the image build and push still run and the deployment job explicitly skips its deployment steps. Ensure the cluster can pull the GHCR package: make the package public or configure an image pull secret in the cluster.

## Problem Statement 2: Linux scripts

### System health monitor

`scripts/system-health-monitor.sh` checks CPU utilization, memory utilization, root filesystem usage, and process count. It prints a metric summary and logs threshold breaches to the console and a log file.

```bash
scripts/system-health-monitor.sh
CPU_THRESHOLD=70 MEMORY_THRESHOLD=75 DISK_THRESHOLD=85 \
  PROCESS_THRESHOLD=400 LOG_FILE=/tmp/health.log \
  scripts/system-health-monitor.sh
```

Defaults: CPU, memory, and disk thresholds are 80%; process threshold is 500. CPU is sampled over one second. A threshold breach is reported when a metric is greater than its threshold.

### Application health checker

`scripts/application-health-checker.sh` follows redirects and reports `UP` only for a final HTTP 2xx response. Connection failures and other HTTP status codes report `DOWN`. It exits with status `0` when up and `1` when down; usage or missing-dependency errors exit with status `2`.

```bash
scripts/application-health-checker.sh https://your-dns-name/
TIMEOUT_SECONDS=10 scripts/application-health-checker.sh http://localhost:4499/
```
