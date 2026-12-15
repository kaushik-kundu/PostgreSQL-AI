# Deployment Guide

This guide covers end‑to‑end deployment of the OCI PostgreSQL infrastructure and the FastAPI search application, including recommended configuration and runtime steps.

## 1) Infrastructure (OCI PostgreSQL in existing networking)

The stack in [`oci_postgres_tf_stack/`](oci_postgres_tf_stack/) provisions a private OCI Database with PostgreSQL DB System and a generated administrator password in Vault. Enable `app_create_vm` to launch the baked app VM and configure noVNC, app startup, and the VM's IAM grants. The app supports pgvector through the PostgreSQL configuration and schema initialization.

LiveLabs supplies the subnets, NSGs, and network rules. The provisioning identity supplies the reservation compartment and existing Vault and key. Use Bastion for internal operator tests with a private VM. Green Button attendees use the reservation's Remote Desktop link directly.

Use a new stack when moving from an older version that owned the network. For an existing stack that already uses supplied networking, update the configuration on the same Resource Manager stack and review a fresh Plan. Changes to the first-boot configuration or image can replace the app VM and change its private IP.

### Option A: Terraform CLI

```bash
cd oci_postgres_tf_stack
terraform init

cat > terraform.tfvars <<'EOF'
compartment_ocid           = "ocid1.compartment.oc1..xxxx"
region                     = "ap-sydney-1"
psql_subnet_ocid           = "ocid1.subnet.oc1..xxxx"
psql_nsg_ocids             = ["ocid1.networksecuritygroup.oc1..xxxx"]
psql_admin_vault_ocid      = "ocid1.vault.oc1..xxxx"
psql_admin_key_ocid        = "ocid1.key.oc1..xxxx"
EOF

terraform plan -out plan.out
terraform apply plan.out
```

### Option B: Oracle Resource Manager (ORM)
- Create Stack → upload `oci_postgres_tf_stack` or Git ref.
- Provide `compartment_ocid`, `psql_subnet_ocid`, `psql_admin_vault_ocid`, and `psql_admin_key_ocid`. The admin username defaults to `postgres`. Supply `psql_nsg_ocids` when LiveLabs provides NSGs; otherwise the subnet security lists must provide the required rules.
- Run **Plan** then **Apply**.

## 2) Application Deployment (search-app)

Choose the setup that matches how you will start the app. Each uses one environment file.

- **Laptop or local scripts (`./run.sh` or `./start.sh`)** use `search-app/.env`. Follow Local setup and Local first run below.
- **Manual private VM test** uses `/etc/searchapp/searchapp.env`. Follow the [private VM acceptance test](#private-vm-acceptance-test-livelabs-image).
- **Terraform image launch** writes that environment file at first boot and runs the app automatically. Follow the [candidate image and Green Button runbook](#6-build-the-image-and-wire-up-the-green-button).

### Prerequisites
- glibc Linux x86_64/ARM64 with systemd, or Apple Silicon macOS 14+
- 2-4 OCPUs/CPU cores, 8 GB RAM minimum, and at least 15 GB free during a clean build
- Linux only: `sudo`, `curl`, GNU tar, `sha256sum`, `ss`, and `flock` (util-linux)
- Reachable PostgreSQL with pgvector (`vector`, `pgcrypto`, and `citext` extensions)

### Local setup

```bash
cd search-app
cp .env.example .env
```

Update `.env` with:
- `DB_HOST`/`DB_NAME`/`DB_USER`/`DB_PASSWORD` (or `DATABASE_URL`)
- `LLM_PROVIDER=ollama` (default); the bootstrap installs the pinned local model
- `STORAGE_BACKEND=local|oci|s3|both` (default `local`)
- `DATA_DIR=${HOME}/.oracle-livelabs/search-app` (default writable root for uploads, model cache, logs, locks, and portable runtime files)
- `OCI_OS_BUCKET_NAME` if using OCI storage
- Upload limits: `MAX_UPLOAD_SIZE_MB` (per-file), `MAX_FILES_PER_SPACE`, `ALLOWED_UPLOAD_EXTENSIONS`
- Deep Research + memory: `DEEP_RESEARCH_PERSISTENT_MEMORY_ENABLED`, `TEXT_PERSISTENT_MEMORY_ENABLED`, `SQL_PERSISTENT_MEMORY_ENABLED`, `IMAGE_PERSISTENT_MEMORY_ENABLED`
- LLM cache: `LLM_CACHE_TTL_SECONDS` (in-process cache)

### Local first run

```bash
./run.sh
```

The app runs at **http://0.0.0.0:8000**.

`run.sh` detects the operating system and calls `bootstrap_linux.sh` or `bootstrap_macos.sh` when a component is
missing. Linux retains the exact pinned Ollama/systemd installation. macOS reuses an existing running or installed
Ollama without upgrading or replacing it; only a genuinely new Mac receives the checksum-pinned self-contained
Ollama 0.31.1 fallback under the user's application home. No Homebrew or sudo installation is required. Both paths
install managed Python 3.14.6, verify the immutable manifest digest for `ibm/granite4:1b-q4_K_M`, and perform
`uv sync --locked` against the committed lockfile. It supports Linux x86_64 and ARM64 and fails closed on any
Linux binary/version or cross-platform model/digest mismatch. The macOS path currently supports Apple Silicon on macOS 14+;
Intel macOS fails fast because the pinned PyTorch release has no Intel wheel.

On a ready host, `run.sh` does not reinstall Ollama, restart its service, query the model registry, pull the model,
or send a preload. If the model is missing, macOS downloads it through the existing Ollama `/api/pull`; if present
but unloaded, it is preloaded with an indefinite keep-alive. An incompatible existing macOS Ollama is left
untouched and produces upgrade guidance. Use `./start.sh` for background operation after initial setup.

Both platform runners create the home storage tree when it is missing and leave it untouched when it already
exists. OCI credentials alone do not enable OCI Object Storage or OCI Generative AI. Those services are used only
after explicitly selecting `STORAGE_BACKEND=oci|both` or `LLM_PROVIDER=oci` and supplying their required settings.

For a clean repeat of the exact build:

```bash
./stop.sh
case "$(uname -s)" in
  Linux)  CLEAN_BUILD=1 FORCE_OLLAMA_REINSTALL=1 ./bootstrap_linux.sh ;;
  Darwin) CLEAN_BUILD=1 FORCE_OLLAMA_REINSTALL=1 ./bootstrap_macos.sh ;;
esac
./start.sh
```

The canonical pins are in `search-app/deploy/versions.env`; Python packages and artifact hashes are in
`search-app/uv.lock`. Linux image dependencies use CPU-only PyTorch wheels and contain no CUDA runtime packages.

Ollama is bound to loopback, so port 11434 requires no firewall rule. Port 8000 exposure is deliberately not
automated: restrict it using the host/cloud firewall or reverse proxy appropriate to the deployment. OCR requires
the native Tesseract executable and is unavailable when that optional host tool is absent.

### Private VM acceptance test (LiveLabs image)

Run these steps as `opc` with `sudo` for system files. The example uses a checkout at `/home/opc/PostgreSQL-AI/search-app`. The final image can use the service unit's default path, `/opt/search-app`.

#### Before setup: prepare the private VM

Use your existing Bastion SSH connection as `opc`. With noVNC set up and the repo checked out at `/home/opc/PostgreSQL-AI/search-app`, install the pinned runtime on a VM with approved download access:

```bash
cd /home/opc/PostgreSQL-AI/search-app
. ./deploy/versions.env
curl -fsSL "https://astral.sh/uv/${UV_VERSION}/install.sh" | sh
sudo install -d -o opc -g "$(id -gn)" -m 0755 /opt/searchapp-python
export UV_PYTHON_INSTALL_DIR=/opt/searchapp-python
"$HOME/.local/bin/uv" python install "$PYTHON_VERSION"
"$HOME/.local/bin/uv" sync --locked --python "$PYTHON_VERSION" --extra pdf --no-dev
.venv/bin/python --version
```

Expect Python 3.14.6. This leaves the OS Python in place and installs pypdf and the pdfplumber fallback. The locked sync removes PyMuPDF if it was installed in this app environment by an earlier build. Allow stateful TCP 5432 ingress to PostgreSQL from the app VM's private IP (/32), and check app-side egress to the DB if it is restricted. This rule fixed the database connection timeout in the smoke test. Keep PostgreSQL on its private endpoint.

#### 1. Create and populate the VM environment file

Use only `/etc/searchapp/searchapp.env` for systemd. The VM launcher disables loading `search-app/.env`. If the service environment file is already populated, skip its creation.

```bash
APP_DIR=/home/opc/PostgreSQL-AI/search-app
sudo install -d -m 0755 /etc/searchapp
if ! sudo test -e /etc/searchapp/searchapp.env; then
  sudo install -o root -g root -m 0600 \
    "$APP_DIR/deploy/searchapp.env.example" /etc/searchapp/searchapp.env
fi
sudoedit /etc/searchapp/searchapp.env
```

- Copy `DB_HOST`, `DB_PORT`, `DB_NAME`, and `DB_USER` from `postgres_app_env`. For an older stack, get the **primary endpoint FQDN** and port from the DB System's connection details. Use database `postgres` and the applied `psql_admin` username (default `postgres`).
- For this manual test, use the **decoded value** from the Vault secret identified by `psql_admin_secret_ocid` and `psql_admin_secret_version` as `DB_PASSWORD`. Leave `DATABASE_URL` and `DB_HOSTADDR` unset for the direct connection.
- Set `LLM_PROVIDER=oci`, `OCI_AUTH_MODE=instance_principal`, and the authorized GenAI compartment, region, and model. The VM needs inference access and connectivity to OCI authentication and GenAI. Set `LLM_PROVIDER=none` for a database-only smoke test while those grants are being set up.
- Generate a separate value for each of `SECRET_KEY` and `BASIC_AUTH_PASSWORD` with `openssl rand -hex 32`. Keep the session key stable across restarts. The environment file stays root-owned and mode `0600`.

#### OCI IAM for the private VM

In the test tenancy, create an IAM dynamic group for the app VM. In the matching rule, use the **Compute instance OCID** of that VM:

```text
instance.id = '<app-vm-instance-ocid>'
```

Create a policy scoped to the compartment authorized for inference. Use the **dynamic group OCID** as the subject and the same **compartment OCID** you set in `OCI_COMPARTMENT_OCID`:

```text
Allow dynamic-group id <dynamic-group-ocid> to use generative-ai-chat in compartment id <genai-compartment-ocid>
```

For the private test, the app reads the PostgreSQL password from the systemd environment file. For the Vault-backed path, create the policy in the secret's compartment or an enclosing compartment. Use the OCID of the compartment containing the secret, which can differ from the compartment containing the shared Vault. Add a Vault grant when the Green Button launcher retrieves that password directly. If a dynamic group covers multiple reservations, scope each grant to the reservation VM and its application-login secret:

```text
Allow dynamic-group id <dynamic-group-ocid> to read secret-bundles in compartment id <secret-compartment-ocid> where all {request.principal.id = '<reservation-app-vm-ocid>', target.secret.id = '<reservation-app-secret-ocid>'}
```

[Dynamic group matching rules](https://docs.oracle.com/en-us/iaas/Content/Identity/dynamicgroups/Writing_Matching_Rules_to_Define_Dynamic_Groups.htm) · [OCI GenAI permissions](https://docs.oracle.com/en-us/iaas/Content/generative-ai/model-permissions.htm) · [OCI Vault IAM](https://docs.oracle.com/en-us/iaas/Content/Identity/policyreference/keypolicyreference.htm)

#### 2. Transfer and install the PostgreSQL CA

On your workstation, use your existing SSH connection to the VM through Bastion. Replace `private-vm` with your SSH alias, or use your existing SSH command through the `opc@…` destination and append the same remote command.

```bash
ssh private-vm 'cat > "$HOME/postgres-ca.pem"' < '/path/to/downloaded/CaCertificate.pub'
```

On the VM:

```bash
sudo install -o root -g root -m 0644 "$HOME/postgres-ca.pem" /etc/searchapp/postgres-ca.pem
```

Set `DB_SSLROOTCERT=/etc/searchapp/postgres-ca.pem`. The launcher uses `verify-full`, which checks the endpoint hostname against the certificate.

#### 3. Install the service and verify the runtime

The app service runs as the unprivileged `searchapp` account. The launcher uses the preinstalled Linux `.venv` and does not download dependencies.

```bash
APP_DIR=/home/opc/PostgreSQL-AI/search-app
if ! id searchapp >/dev/null 2>&1; then
  sudo useradd --system --user-group --no-create-home searchapp
fi
sudo install -m 0644 "$APP_DIR/deploy/searchapp.service" /etc/systemd/system/searchapp.service
sudo install -d -m 0755 /etc/systemd/system/searchapp.service.d
sudo tee /etc/systemd/system/searchapp.service.d/checkout.conf >/dev/null <<'EOF'
[Service]
WorkingDirectory=/home/opc/PostgreSQL-AI/search-app
ExecStart=
ExecStart=/bin/bash /home/opc/PostgreSQL-AI/search-app/deploy/run-vm.sh
EOF
sudo -u searchapp test -r "$APP_DIR/deploy/run-vm.sh"
sudo -u searchapp "$APP_DIR/.venv/bin/python" --version
sudo -u searchapp test -r /etc/searchapp/postgres-ca.pem
```

If the interpreter works for `opc` but returns Permission denied for `searchapp`, run `namei -l "$APP_DIR/.venv/bin/python"`. On the test VM, `/home/opc` was mode 0700. We granted traversal with `sudo setfacl -m u:searchapp:--x /home/opc` and reran the interpreter check. For an app installed at `/opt/search-app`, omit the checkout override.

The app still uses pinned MiniLM weights from Hugging Face for local embeddings when OCI GenAI generates answers. Set `MODEL_CACHE_DIR=/var/lib/searchapp/models` in `searchapp.env`. This avoids the permission error caused by the example's `/opt/search-app/models` path on the VM whose checkout is under `/home/opc`.

Populate the cache with approved download access, then verify it offline. On a no-egress VM, transfer the complete pre-populated cache, preserving symlinks and making it accessible to `searchapp`, then run the offline check.

```bash
cd /home/opc/PostgreSQL-AI/search-app
sudo install -d -o searchapp -g searchapp -m 0750 /var/lib/searchapp/models
for offline in 0 1; do
  sudo -u searchapp env SEARCHAPP_LOAD_DOTENV=0 HF_HUB_OFFLINE="$offline" \
    MODEL_CACHE_DIR=/var/lib/searchapp/models HF_HOME=/var/lib/searchapp/models \
    .venv/bin/python -c 'from app.embeddings import embed_texts; print(len(embed_texts(["cache test"])[0]))' || break
done
```

Expect `384` on each pass.

#### 4. Start the service and verify noVNC

Stop any manually started app occupying port 8000. Start the service and inspect readiness:

```bash
sudo systemctl daemon-reload
sudo systemctl enable --now searchapp.service
curl -fsS http://127.0.0.1:8000/api/ready
```

If readiness fails while the app is starting, retry after initialization. Inspect failures with `sudo journalctl -u searchapp.service -n 80 --no-pager`. If the service was already running when you changed `searchapp.env`, run `sudo systemctl restart searchapp.service` to load the new values.

In noVNC, unlock the desktop if needed. During the admin smoke test, `loginctl list-sessions` over SSH identified the `oracle` graphical session. Use `sudo loginctl unlock-session <desktop-session-id>` for a session that supports it. Open `http://127.0.0.1:8000` in the browser **inside noVNC**. If the browser prompts for HTTP Basic Auth, use `admin` by default and the configured `BASIC_AUTH_PASSWORD`.

Stage the sample PDFs from the repo on the VM. Run as `opc`:

```bash
DEST='/home/oracle/Workshop Files'
ORACLE_GROUP=$(id -gn oracle)
sudo install -d -o oracle -g "$ORACLE_GROUP" -m 0750 "$DEST"
sudo install -o oracle -g "$ORACLE_GROUP" -m 0640 \
  /home/opc/PostgreSQL-AI/dataset/*.pdf "$DEST/"
```

In noVNC, select **Upload → Home → Workshop Files → US Medicare And You 2027.pdf**. Ask **“When is Medicare Open Enrollment, and what changes can I make during that period? Cite the handbook section.”** The private VM returned `ready: true`, retrieved six matches, and produced an LLM answer citing Section 4, page 75. Expand a match to verify the citation against the PDF. The comparison between Part A and Part B returned insufficient context in the first test, so use the Open Enrollment question for the repeatable check. Look for `OCI client initialized via instance principal` in the journal to confirm the authentication path.

#### 5. Verify automatic startup after a VM reboot

In OCI Console, go to **Compute → Instances → app VM → Reboot**. Use the normal reboot option. Reconnect through Bastion when the VM is back, then run these checks before manually starting or restarting the app:

```bash
sudo systemctl is-enabled searchapp.service
sudo systemctl is-active searchapp.service
curl -fsS --retry 10 --retry-connrefused --retry-delay 3 http://127.0.0.1:8000/api/ready
sudo journalctl -u searchapp.service -b -n 80 --no-pager
```

Expect `enabled`, `active`, and `"ready":true`. Open noVNC and repeat the Open Enrollment question. Check for the instance-principal initialization log after the query. [OCI instance reboot](https://docs.oracle.com/en-us/iaas/Content/Compute/Tasks/restartinginstance-reboot-instance.htm)

#### 6. Build the image and wire up the Green Button

**Latest verified result, December 14, 2026.** The internal launch passed the PDF upload, OCI GenAI answer, and citation checks after the operator allowed PostgreSQL ingress and forwarded local port `8080` to the private app VM on port `6080`. The app also signed in automatically as `livelabs-workshop@session.invalid` in a fresh Firefox private window after the idle-session fix was installed. The attendee-facing Green Button launch, reconnect after idle on the fresh candidate, and teardown still need verification in LiveLabs.

##### Configure and launch the private candidate

Upload the full stack directory, including `schema.yaml` and `scripts/`. Use Terraform 1.4 or newer. Plan first and confirm the expected app VM, database, and IAM changes before applying.

| Resource Manager field | Private test value |
| --- | --- |
| **Launch the app VM** (`app_create_vm`) | On |
| App image and subnet (`app_image_ocid`, `app_subnet_ocid`) | Candidate image and existing private app subnet in the deployment region |
| App and PostgreSQL NSGs (`app_nsg_ocids`, `psql_nsg_ocids`) | Existing NSG OCIDs, when supplied by the network owner |
| **Connect the app as PostgreSQL administrator** (`app_use_test_admin_login`) | On. Leave the dedicated app-login fields blank. |
| OCI GenAI model and Chat policy | Use the tested model, with Grok 4.7 as the stack default. Leave **Create the OCI GenAI Chat policy** on unless an existing grant covers the VM. |
| Root tenancy OCID and deployment compartment | Supply both. Terraform discovers the IAM home region from the tenancy OCID. |
| Public IP and administrator SSH public key | Leave the public IP off for this test. Supply the SSH public key if you need operator diagnostics through Bastion. |

Terraform creates or reuses the app VM dynamic group and writes IAM policies in the tenancy home region. The Compute VM, PostgreSQL, and Vault resources stay in the deployment region. If Terraform creates the group in a compartment shared with other VMs, use an approved `app_managed_group_tag_key` to narrow membership. The Vault grant matches the exact VM and secret. Keep `tenancy_ocid` set for IAM cleanup.

Allow private TCP `5432` from the app NSG to the PostgreSQL NSG. During an internal test without NSGs, allow it from the current `app_private_ip` as a `/32`. Update that exception if Terraform replaces the VM. The app also needs the approved OCI authentication, Secrets, and GenAI paths. The VM reads its VNC password through link-local IMDSv2. Python, the app, noVNC, and the model files are baked into the image, so startup needs no public package or model downloads.

##### Verify the desktop and app

1. For the internal test, forward Mac port `8080` through Bastion to the current `app_private_ip` on port `6080`. Use the latest Apply job's sensitive `remote_desktop` output. If the log masks it, retrieve `outputs.remote_desktop.value` from the job state. The full URL contains the generated VNC password, so share it only with the reservation owner. Replacing the VM in the same stack can reuse the stack's generated password.
2. Wait for noVNC to accept the link and for the desktop to open the app. The stack skips the old desktop-download hooks and queues the password reset, VNC desktop, and Websockify after cloud-init. The browser waits for app readiness separately. The Git checkout is already baked into the image. Provisioning does not pull from GitHub.
3. Inside the noVNC desktop, open Firefox in a fresh private window and navigate to `http://127.0.0.1:8000` if needed. Expect automatic sign-in as `livelabs-workshop@session.invalid`. Upload *US Medicare And You 2027.pdf*, enable **AI**, and ask **“When is Medicare Open Enrollment, and what changes can I make during that period? Cite the handbook section.”** Open a cited reference. Reconnect after idle and repeat the workspace and citation checks without registering.

On an earlier launch, Websockify started roughly six and a half minutes after the first boot log entry. The journal showed a failed LiveLabs desktop helper download and cloud-init waiting for a service ordered after cloud-init itself. The current stack queues the desktop services without waiting, in the order **password reset → VNC desktop → Websockify**. Re-measure the listener and app readiness on the next clean launch before setting the Green Button handoff timing.

For operator diagnostics, SSH to the app VM and run:

```bash
sudo cloud-init status --long
sudo journalctl -b -u cloud-final.service -u resetvncpwd.service \
  -u vncserver_oracle@:1.service -u websockify.service -u searchapp.service --no-pager
curl -fsS --max-time 5 http://127.0.0.1:8000/api/ready
```

- **noVNC is unreachable.** Check that the tunnel targets the replacement VM and that Websockify is listening on TCP `6080`.
- **VNC authentication fails.** Check `resetvncpwd.service`. On one candidate, `216/GROUP` prevented the reset from running. The corrected unit runs as `oracle` using that account's primary group. Verify the reset without printing the password.
- **The app page won’t connect.** If `searchapp.service` logs PostgreSQL pool timeouts, check TCP `5432` from the app VM to the DB System before changing app settings. If the launcher logs a Vault error, check the scoped IAM grant and the VM's path to OCI authentication and Secrets. Keep TCP `8000` bound to loopback.

##### Smoke test before capturing the image

Update the image-source checkout to the intended revision and run the locked sync from **Before setup**. Verify the app interpreter has both PDF readers and neither PyMuPDF import name. This check uses the same service account as the app.

```bash
APP_DIR=/home/opc/PostgreSQL-AI/search-app
sudo -u searchapp "$APP_DIR/.venv/bin/python" -c '
from importlib.util import find_spec
import pdfplumber
import pypdf
assert find_spec("fitz") is None and find_spec("pymupdf") is None
print(f"pypdf {pypdf.__version__}, pdfplumber {pdfplumber.__version__}")
'
sudo systemctl restart searchapp.service
curl -fsS --retry 20 --retry-connrefused --retry-delay 3 http://127.0.0.1:8000/api/ready
```

1. Expect `"ready":true`. Open the app in a fresh private Firefox window inside noVNC. Use an empty workspace so previously indexed chunks cannot satisfy the test.
2. Upload *US Medicare And You 2027.pdf* and *US Tax Guide 2025.pdf* from **Home → Workshop Files**. Verify both return search matches with readable text.
3. Enable **AI** and ask **“When is Medicare Open Enrollment, and what changes can I make during that period? Cite the handbook section.”** Verify the October 15–December 7 dates in the referenced handbook. Open the reference and verify that it serves the original PDF.
4. In a workspace containing the tax guide, ask **“According to the tax guide, what are the federal income tax filing statuses?”** Open the reference and verify the answer against the guide.
5. Run the cleanup only after the smoke test passes. After capture, launch a fresh VM from the new image, repeat the dependency, upload, and citation checks, and rerun the installed-package inventory for CorpArch.

The workshop uses text-layer PDFs. Its VM configuration disables PDF OCR. For local scanned-PDF testing, use the `pdf` extra, Tesseract, and `OCR_PDF=true`.

##### Clean and capture the image

Install the intended app revision on the source and complete the smoke test before cleaning it. Close private Firefox windows and clear test data and saved credentials from any regular browser profile used for testing. Remove manually copied test PDFs. Keep approved workshop assets. Download and validate the LiveLabs cleanup archive before sealing the image. Keep the checkout, Python environment, model cache, app service, and noVNC files.

Run the following as `opc` on the image source. Review the upload listing before deleting it.

```bash
sudo systemctl stop delay-websockify.timer delay-vncserver.timer
sudo systemctl stop websockify.service vncserver_oracle@:1.service \
  resetvncpwd.service searchapp.service
sudo rm -f -- /home/oracle/.vnc/passwd /etc/searchapp/searchapp.env \
  /etc/searchapp/postgres-ca.pem /run/searchapp.env
rm -f -- /home/opc/PostgreSQL-AI/search-app/.env /home/opc/postgres-ca.pem
sudo find /var/lib/searchapp/uploads -mindepth 1 -print
```

If the directory contains only smoke-test uploads, clear it with `sudo find /var/lib/searchapp/uploads -mindepth 1 -delete`. Verify that the runtime and model cache survived, then run the extracted LiveLabs cleanup wrapper last. It clears the source SSH keys and cloud-init instance state.

```bash
sudo systemctl is-enabled searchapp.service
sudo -u searchapp /home/opc/PostgreSQL-AI/search-app/.venv/bin/python --version
sudo du -sh /var/lib/searchapp/models
sudo bash /tmp/livelabs-image-cleanup.sh
```

From the existing SSH session, verify that `/home/oracle/.vnc/passwd`, `/etc/searchapp/searchapp.env`, and `/var/lib/cloud/instance/user-data.txt` are absent. Capture the image in the OCI Console without rebooting or reconnecting to noVNC. Use the new image OCID as a launch input and keep the Terraform password reset so the new VM can create its own password file. [LiveLabs image cleanup](https://github.com/oracle-livelabs/common/blob/main/sample-livelabs-templates/create-labs/labs/7-labs-create-custom-image-for-marketplace/7-labs-create-custom-image-for-marketplace.md#task-1-clean-up-instance-for-image-capture)

##### Validate the Green Button reservation

Use the tested candidate through the approved private Marketplace image launch path. Set `app_assign_public_ip` only for the approved LiveLabs noVNC path. Set `app_novnc_public_origin` if LiveLabs supplies a named HTTPS or alternate listener. Keep PostgreSQL private. For this stack's dedicated DB System per reservation, keep **Connect the app as PostgreSQL administrator** checked. Each reservation gets its own generated Vault secret. A shared DB System needs separate app roles and credentials for each reservation.

Have LiveLabs provide app-to-database NSG connectivity and deliver the reservation's Remote Desktop link once the desktop and app are ready. Test one reservation from an attendee laptop without a local tunnel or SSH. Then test two simultaneous reservations, confirm each only sees its own data, and verify teardown.

## 3) Image Model Requirements (VM Host)

If you want image captioning + embeddings:

```bash
uv sync --locked --python 3.14.6 --extra image
```

These install:
- OpenCLIP (image embeddings)
- Transformers (captioning: BLIP/LLaVA)

## 4) Validation Checklist

1) **Health**: `GET /api/health`
2) **Ready**: `GET /api/ready` (tables/indexes/extensions)
3) **Upload** a PDF or TXT and confirm chunking + search.
4) **Upload** an image and confirm:
   - Library shows thumbnail
   - Image search returns cards
5) **Deep Research**: open the DR modal and ask a question; confirm sessions + history logging.

## 5) Recommended Production Patterns

- Run on OCI Compute with private access to the DB.
- Keep the default local home storage for a single node. Explicitly enable OCI Object Storage for multi-node or durable object-storage deployments.
- Use systemd for the API service.
- Restrict CORS + rotate credentials.

## LiveLabs systemd service

Use the [checked-in service unit](search-app/deploy/searchapp.service) and the [private VM setup](#private-vm-acceptance-test-livelabs-image). The unit gets its configuration from `/etc/searchapp/searchapp.env`.

## Cost Sizing (OCI Estimate)

> **Note:** These are directional estimates only. Actual costs depend on region, discounts, and usage patterns.

Assumptions:
- **Compute VM**: E5.Flex, 2 OCPUs, 16 GB RAM, 250 GB boot volume.
- **OCI PostgreSQL**: 2 OCPUs, 16 GB RAM, **300k IOPS** profile.
- **Object Storage**: 100 GB data storage.
- **Local inference**: Ollama + the 1 GB quantized Granite model on the Compute VM; no per-token API charge.

Estimated monthly cost components:
- **Compute VM** (2 OCPU/16 GB + 250 GB boot volume): *~$120–$250/month*
- **OCI PostgreSQL** (2 OCPU/16 GB, 300k IOPS): *~$450–$900/month*
- **Object Storage** (100 GB): *~$3–$6/month*
- **Local inference**: included in the Compute VM estimate (allow roughly 2 GB additional disk/RAM headroom).

**Estimated total:** *~$620–$1,356/month* (approximate)

To refine this:
- Use the **OCI Pricing Calculator** with your exact region.
- Include outbound bandwidth and backup retention if applicable.

## Ops Runbook (Day‑2 Operations)

### Daily/Weekly
- Monitor app logs: `$HOME/.oracle-livelabs/search-app/logs/searchapp.log`.
- Review DB health (`/api/ready`, PostgreSQL alerts).
- Check disk usage for `$HOME/.oracle-livelabs/search-app/uploads/`.

### Monthly
- Rotate credentials (DB, Basic Auth, OCI tokens).
- Re-evaluate IVFFlat lists/probes as corpus grows.
- Archive or purge stale uploads if needed.

### Incident Response
- **Search errors**: check DB connectivity + pgvector extension.
- **Image search errors**: verify OpenCLIP deps and `/api/image-assets/{id}/thumbnail`.
- **RAG errors**: run `systemctl status ollama`, `python scripts/verify_ollama.py --smoke`, then `/api/llm-test`.
- **Deep Research tables missing**: run `psql "$DATABASE_URL" -f schema_v3.sql` or restart to let `app/db.py` create DR tables.

## Security Hardening Checklist

- Restrict CORS (`ALLOW_CORS=false` or set explicit origins).
- Change all default credentials (Basic Auth + app session secrets).
- Store secrets in OCI Vault or environment variables (never commit .env).
- Restrict DB access to private subnet/NSG rules.
- Enable HTTPS in front of FastAPI (NGINX/OCI LB).
- Limit upload size (`MAX_UPLOAD_SIZE_MB` per file), validate file types, and cap per-space uploads (`MAX_FILES_PER_SPACE`).
- Remove any Valkey/Redis configs; the platform is Postgres-only for persistence.
- Enable OS-level firewall; expose port 8000 only to trusted networks.
- Never add ingress for Ollama port 11434. It is bound to loopback because the local API has no authentication.
