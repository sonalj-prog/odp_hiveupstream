ODP Unit Tests End-to-End Pipeline — Engineering Handoff
1. Executive Summary & Scope
This handoff documents the Multi-OS ODP & Upstream Unit Test Pipeline (Unit_test_Pipeline), maintained in /Users/Sonal J/odp_hiveupstream.

Jenkins Job URL: Unit_test_Pipeline
Git Repository: https://github.com/sonalj-prog/odp_hiveupstream.git
Local Path: /Users/Sonal J/odp_hiveupstream
Active Branch: feature/upstream-components-enable (HEAD c89b041, ahead of main by 22 commits, not yet pushed to origin)
Jenkins Sync Status: Jenkins server currently has commit e98da82; commit c89b041 (ClickHouse build-exit-code fix) is committed locally and not yet uploaded to Jenkins config.xml.
Supported Scope: 18 selectable component/version targets across 8 build/test ecosystems (Hive, Pinot, HBase, Airflow, Celeborn, ClickHouse, Flink, Gravitino, JupyterHub) running on 5 target OS families (RHEL 8, RHEL 9, RHEL 10, Ubuntu 20.04, Ubuntu 22.04).
Note on Related System (Out of Scope): There is a separate Docker-based harness in acceldata-io/test-utilities (execute_unit_tests.py + build-and-test.sh + aggregate_test_results.py, seen in Jenkins build #131). That system is distinct from odp_hiveupstream / Unit_test_Pipeline, which executes natively over SSH on dedicated target OS hosts without Docker.

2. System Architecture & Workflow Diagrams
2.1 End-to-End Architecture Diagram

+======================================================================================+
|                           CONTROL PLANE (Jenkins Server)                             |
|  http://95.216.35.136:8080/job/Unit_test_Pipeline/                                   |
|  - Inline CpsFlowDefinition (Jenkinsfile ~189.6 KB, embeds scripts as Base64)        |
|  - Concurrent builds enabled | Build retention: 20 | Global timeout: 48h             |
+==========================================+===========================================+
                                           | schedules stage on label
                                           v
+======================================================================================+
|                       ORCHESTRATOR AGENT (usdc_runner, 8 executors)                  |
|  Workspace: /root/workspace/Unit_test_Pipeline                                       |
|  1. deleteDir() -> decode Base64 -> hive-ci.sh (3 chunks) + allure_from_surefire.py  |
|  2. Validate parameters (IPv4, branch/module regex, SSH key via SSH_PEM or Creds)    |
|  3. Execute local driver phases: connect -> check-os -> bootstrap-tools ->           |
|     verify-tools -> checkout -> build -> pack -> cleanup                             |
|  4. Post-process XML -> allure_from_surefire.py -> JUnit + Allure 2 + Artifacts      |
+==========================================+===========================================+
                                           |
                       SSH / SCP (BatchMode, IdentitiesOnly, Port 22)
                       Keepalive: ServerAliveInterval=30, CountMax=20
                                           |
                                           v
+======================================================================================+
|                   TARGET OS HOST (e.g., Rocky 8.10 @ 10.100.11.13)                   |
|                   SSH User: acceldata  |  OS verified via /etc/os-release            |
|                                                                                      |
|  +--------------------------------------------------------------------------------+  |
|  | SHARED PERSISTENT TOOL CACHE: ~/hive-ci-tools/  (locked via .bootstrap.lock)   |  |
|  |  - jdk-{8,17,25}/                (Temurin via api.adoptium.net)                |  |
|  |  - apache-maven-{3.8.6,3.9.6,3.9.9,3.9.12,3.9.16,3.10.0}/ (SHA-512 verified)   |  |
|  |  - git-bin/                      (Static Git 2.56.0 fallback, SHA-256)         |  |
|  |  - uv-0.13.9/, uv-cache/, uv-python/{3.11,3.12} (SHA-256 verified)             |  |
|  |  - node-v24.22.3-linux-{x64,arm64}/             (SHA-256 verified)             |  |
|  |  - micromamba-2.10.0-0, mamba/, clang-19.1.7-env/ (clang, clang++, ld.lld)     |  |
|  +--------------------------------------------------------------------------------+  |
|                                                                                      |
|  +--------------------------------------------------------------------------------+  |
|  | MAVEN REPOSITORY CACHE                                                         |  |
|  |  - ~/.m2/hive-ci/<PROJECT>/      (Hive, Pinot, Celeborn, Flink — isolated)     |  |
|  |  - ~/.m2/repository/             (HBase — default local repo)                  |  |
|  +--------------------------------------------------------------------------------+  |
|                                                                                      |
|  +--------------------------------------------------------------------------------+  |
|  | ISOLATED PER-BUILD WORKSPACE (deleted in Cleanup stage)                        |  |
|  |  ~/hive-ci-jenkins/<BUILD_TAG>/<PROJECT>-<OS>/                                 |  |
|  |   ├── hive-ci.sh            (uploaded driver copy)                             |  |
|  |   ├── job.env               (exported env + sources tools-env.sh)              |  |
|  |   ├── tools-env.sh          (per-run JAVA_HOME & PATH isolation)               |  |
|  |   ├── *-settings.xml        (per-run Maven Central mirror / ODP staging repos) |  |
|  |   ├── source/               (shallow git clone + component patches/submodules) |  |
|  |   ├── venv-* / build-clickhouse/ / airflow-home/ / node-tools/                 |  |
|  |   ├── results/              (logs, exit-code, XMLs, properties, coverage)      |  |
|  |   └── results.tgz           (packed & copied back to usdc_runner)              |  |
|  +--------------------------------------------------------------------------------+  |
+==========================================+===========================================+
                                           | Outbound HTTPS
                                           v
+======================================================================================+
|                         EXTERNAL REGISTRIES & ARTIFACT MIRRORS                       |
|  - GitHub (source repos, static-git, uv, micromamba, Airflow constraints)            |
|  - Acceldata Nexus: https://repo1.acceldata.dev/repository/                          |
|      * odp-central/          (Maven Central mirror for HBase, Celeborn, Flink)       |
|      * odp-staging-central/  (ODP Hive & ODP Pinot snapshots/releases)               |
|      * odp-staging-release/  (ODP 3.3.6.6-1011 published releases)                   |
|  - api.adoptium.net (Temurin JDKs)  |  archive.apache.org (Apache Maven)             |
|  - pypi.org / files.pythonhosted.org  |  nodejs.org  |  conda.anaconda.org/conda-forge|
+======================================================================================+
2.2 End-to-End Execution Flow Diagram

[Build Triggered with Parameters]
               |
               v
+--------------------------------------+
| 0. Workspace Prep (usdc_runner)      |
|    deleteDir()                       |
|    Decode 3x B64 -> hive-ci.sh       |
|    Decode 1x B64 -> allure_from_*.py |
+------------------+-------------------+
                   v
+--------------------------------------+
| 1. Check Jenkins Executor            |
|    Verify bash,ssh,scp,python3,      |
|    tar,base64 on usdc_runner         |
+------------------+-------------------+
                   v
+--------------------------------------+
| 2. Validate Parameters & Plan Combos |
|    - >=1 project & >=1 OS selected   |
|    - Strict IPv4, user, port, branch |
|    - Token regex & no leading '-'    |
|    - Build Cartesian combos list     |
|    - Set currentBuild.description    |
+------------------+-------------------+
                   v
+--------------------------------------+
| 3. Prepare SSH Key                   |
|    SSH_PEM? -> Base64 -> .build-key  |
|      (umask 077, 600, ssh-keygen -y) |
|    Else -> Jenkins cred              |
|      'hive-cluster-ssh-key'          |
+------------------+-------------------+
                   v
+======================================================================+
| FOR EACH (Project x OS) COMBO  [timeout: 24 HOURS per combo]         |
|                                                                      |
|  4. Prepare SSH (connect)                                            |
|     -> Probe StrictHostKeyChecking=accept-new                        |
|     -> Verify SSH true, get $HOME, mkdir $REMOTE_ROOT/results        |
|     -> scp hive-ci.sh & job.env to $REMOTE_ROOT                      |
|               | (if fails -> mark FAILURE, skip combo)               |
|               v                                                      |
|  5. Check OS (check-os -> remote-check-os)                           |
|     -> Parse /etc/os-release; enforce exact OS family & version      |
|               |                                                      |
|               v                                                      |
|  6. Install Tools (bootstrap-tools -> remote-bootstrap-tools)        |
|     -> flock ~/hive-ci-tools/.bootstrap.lock                         |
|     -> Reuse or download+checksum JDK/Maven/Git/uv/Python/Node/Clang |
|     -> Write per-run $REMOTE_ROOT/tools-env.sh                       |
|               |                                                      |
|               v                                                      |
|  7. Verify Tools (verify-tools -> remote-verify-tools)               |
|     -> Confirm exact versions on SSH PATH; write environment.props   |
|               |                                                      |
|               v                                                      |
|  8. Checkout Source (checkout -> remote-checkout)                    |
|     -> Shallow clone (--single-branch --depth 1, 1 retry)            |
|     -> Record source.properties                                      |
|     -> Apply ODP Hive patches (4) OR ClickHouse submodules (124)     |
|               |                                                      |
|               v                                                      |
|  9. Run Tests (build -> remote-build)                                |
|     -> Dispatch by component recipe (Maven / Gradle / pytest / gtest)|
|     -> Record build-exit-code or maven-exit-code                     |
|     -> On failure: catchError(FAILURE), STILL proceed to Collect     |
|               |                                                      |
|               v                                                      |
| 10. Collect Reports (pack -> remote-pack + scp + allure script)      |
|     -> Harvest TEST-*.xml into results/{surefire,failsafe}-reports   |
|     -> Tarball results.tgz -> scp_from -> extract to LOCAL_RESULTS   |
|     -> Write combo.properties                                        |
|     -> Run allure_from_surefire.py -> Allure JSON + summary.props    |
|               |                                                      |
|               v (ALWAYS via finally block if connected)              |
| 11. Cleanup (cleanup)                                                |
|     -> Remote: rm -rf $REMOTE_ROOT (preserves ~/hive-ci-tools & .m2) |
|     -> Local:  rm ssh-key, known_hosts, job.env, results.tgz         |
+======================================================================+
                   |
                   v
+--------------------------------------+
| 12. Post { Always }                  |
|    - Scrub .build-ssh-key & run/*    |
|    - junit('results/**/TEST-*.xml')  |
|    - archiveArtifacts('results/**')  |
|    - If *-result.json exists:        |
|        allure(results: allure-results)|
+--------------------------------------+
2.3 Inline Script Packaging Architecture
Because Unit_test_Pipeline is configured in Jenkins as an inline CpsFlowDefinition (it does not clone odp_hiveupstream from Git), Jenkinsfile carries the entire runtime payload embedded inside sh '''...''' heredocs.

Groovy JVM Constraint: A single Groovy string literal cannot exceed 65,535 UTF-8 bytes.
Solution: scripts/hive-ci.sh (~106.7 KB raw, ~142 KB base64) is split across three 76-character-wrapped base64 chunks, and scripts/allure_from_surefire.py (~7.8 KB raw) is embedded as a fourth chunk:
END_HIVE_CI_B64 (Jenkinsfile lines 100–706) → base64 -d > hive-ci.sh
END_HIVE_CI_B64_2 (Jenkinsfile lines 711–1317) → base64 -d >> hive-ci.sh
END_HIVE_CI_B64_3 (Jenkinsfile lines 1322–1986) → base64 -d >> hive-ci.sh
END_ALLURE_B64 (Jenkinsfile lines 1990–2128) → base64 -d > allure_from_surefire.py
3. Repository & File Inventory
File	Size / Lines	Responsibility
Jenkinsfile
189,650 B / 2,491 lines
Declarative pipeline, parameter definitions, input validation, pure-Groovy sandbox-safe Base64 encoder (@NonCPS base64Encode), Base64 payload unpack, per-combo orchestration with catchError & finally cleanup, JUnit/Allure/Artifact publishing.
scripts/hive-ci.sh
106,750 B / 2,441 lines
Dual-mode Bash driver (set -euo pipefail). Local phases (connect, check-os, bootstrap-tools, verify-tools, checkout, build, pack, cleanup) run on usdc_runner; remote-* phases run on the target IP via bash -lc. Includes an offline self-test suite.
scripts/allure_from_surefire.py
7,792 B / 221 lines
Python 3 report processor. Parses every TEST-*.xml recursively, emits Allure 2 *-result.json files, parses Maven failed modules from maven-build.log, computes authoritative pass/fail status, writes summary.properties and failed-tests.txt.
README.md
17,056 B / 200 lines
Operator documentation, component matrix, usage examples, and administrator requirements.
4. Complete Component Matrix (All 18 Checkboxes)
#	Checkbox Parameter	PROJECT ID	Repository	Default Ref	GIT_BRANCH Applies?	Build System & Toolchain	Default Test Scope	Maven Repo / Isolation
1
ODP_UPSTREAM_HIVE
odp-upstream-hive
acceldata-io/hive.git
ODP-main
Yes
Java 17, Maven 3.9.16 (-Xmx2g)
55 default reactor modules (-N per module, itests off)
~/.m2/hive-ci/odp-upstream-hive
2
HIVE_UPSTREAM
hive-upstream
apache/hive.git
rel/release-4.1.0
Yes
Java 17, Maven 3.9.16 (-Xmx2g)
55 default reactor modules (2-phase install, itests off)
~/.m2/hive-ci/hive-upstream
3
PINOT_ODP
pinot-odp
acceldata-io/pinot.git
ODP-main
Yes
Dynamic from pom.xml (default Java 17, Maven 3.9.12, -Xms512m -Xmx6g)
Full reactor (-T 4 -fn, integration tests enabled)
~/.m2/hive-ci/pinot-odp
4
PINOT_UPSTREAM
pinot-upstream
apache/pinot.git
master
Yes
Dynamic from pom.xml (default Java 25, Maven 3.10.0, -Xms512m -Xmx6g)
Full reactor (-T 4 -fn, integration tests enabled)
~/.m2/hive-ci/pinot-upstream
5
HBASE_ODP
hbase-odp
acceldata-io/hbase.git
ODP-main
Yes
Java 8, Maven 3.9.6 (-Xmx2g), -Dzookeeper.version=3.8.4
Profile runSmallTests (overrideable via TEST_PROFILE)
Default ~/.m2/repository
6
HBASE_UPSTREAM
hbase-upstream
apache/hbase.git
branch-2.6
Yes
Java 8, Maven 3.9.6 (-Xmx2g)
Profile runSmallTests
Default ~/.m2/repository
7
AIRFLOW_ODP_2_8_3
airflow-odp-2-8-3
acceldata-io/airflow.git
ODP-main
No (fixed)
uv 0.13.9, Python 3.11, ODP OS prereqs
tests/utils tests/serialization (--skip-db-tests)
$REMOTE_ROOT/venv-airflow-2.8.3-odp
8
AIRFLOW_ODP_3_2_2
airflow-odp-3-2-2
acceldata-io/airflow.git
ODP-main-3.2.2
No (fixed)
uv 0.13.9, Python 3.12, ODP OS prereqs
airflow-core/tests/unit/{utils,serialization} + Ranger auth tests
$REMOTE_ROOT/venv-airflow-3.2.2-odp
9
AIRFLOW_UPSTREAM_2_8_3
airflow-upstream-2-8-3
apache/airflow.git
2.8.3
No (fixed)
uv 0.13.9, Python 3.11
tests/utils tests/serialization (--skip-db-tests)
$REMOTE_ROOT/venv-airflow-2.8.3-upstream
10
AIRFLOW_UPSTREAM_3_2_2
airflow-upstream-3-2-2
apache/airflow.git
3.2.2
No (fixed)
uv 0.13.9, Python 3.12
airflow-core/tests/unit/{utils,serialization} (--skip-db-tests)
$REMOTE_ROOT/venv-airflow-3.2.2-upstream
11
CELEBORN_UPSTREAM_0_6_2
celeborn-upstream-0-6-2
apache/celeborn.git
v0.6.2
No (pinned)
Java 8, Maven 3.9.9 (-Xmx2g)
Whole reactor (or COMPONENT_TEST_MODULES)
~/.m2/hive-ci/celeborn-upstream-0-6-2
12
CELEBORN_UPSTREAM_0_6_3
celeborn-upstream-0-6-3
apache/celeborn.git
v0.6.3
No (pinned)
Java 8, Maven 3.9.9 (-Xmx2g)
Whole reactor (or COMPONENT_TEST_MODULES)
~/.m2/hive-ci/celeborn-upstream-0-6-3
13
CLICKHOUSE_UPSTREAM_25_5_4_38
clickhouse-upstream-25-5-4-38
ClickHouse/ClickHouse.git
v25.5.4.38-stable
No (pinned)
CMake + Ninja + conda-forge clang/clang++/lld 19.1.7; host cmake,ninja,python3,git,nasm,yasm,gawk
All gtests in unit_tests_dbms (~11,398 tests; or gtest filter)
$REMOTE_ROOT/build-clickhouse
14
FLINK_UPSTREAM_1_19_1
flink-upstream-1-19-1
apache/flink.git
release-1.19.1
No (pinned)
Java 8, Maven 3.8.6 (-Xmx2g)
flink-core (default; or COMPONENT_TEST_MODULES)
~/.m2/hive-ci/flink-upstream-1-19-1
15
FLINK_UPSTREAM_2_2_1
flink-upstream-2-2-1
apache/flink.git
release-2.2.1
No (pinned)
Java 17, Maven 3.8.6 (-Xmx2g)
flink-core (default; or COMPONENT_TEST_MODULES)
~/.m2/hive-ci/flink-upstream-2-2-1
16
GRAVITINO_UPSTREAM_1_3_0
gravitino-upstream-1-3-0
apache/gravitino.git
v1.3.0
No (pinned)
Java 17, project ./gradlew wrapper
test task (-PskipWeb=true -PskipITs -PskipDockerTests=true)
Gradle default cache
17
JUPYTERHUB_UPSTREAM_5_2_1
jupyterhub-upstream-5-2-1
jupyterhub/jupyterhub.git
5.2.1
No (pinned)
uv 0.13.9, Python 3.12, Node.js v24.22.3, configurable-http-proxy
pytest jupyterhub/tests (no Playwright browser tests)
$REMOTE_ROOT/venv-jupyterhub-5.2.1
18
JUPYTERHUB_UPSTREAM_5_5_0
jupyterhub-upstream-5-5-0
jupyterhub/jupyterhub.git
5.5.0
No (pinned)
uv 0.13.9, Python 3.12, Node.js v24.22.3, configurable-http-proxy
pytest jupyterhub/tests
$REMOTE_ROOT/venv-jupyterhub-5.5.0
5. Parameters & Input Validation Rules
Validation runs twice: first in Jenkinsfile (Groovy) before SSH is touched, and again in hive-ci.sh:require_local_env() (Bash) for defense in depth.

Parameter	Type / Default	Validation Rules
18 component booleans
booleanParam (false)
At least one must be true.
AIRFLOW_TEST_PATHS
string ('')
Regex ^[A-Za-z0-9._/ -]*$; rejects .., leading /, or /.
COMPONENT_TEST_MODULES
string ('')
Regex ^[A-Za-z0-9._:,/* -]*$; rejects ..; splits on whitespace/commas (component_tokens) and rejects any token starting with - (prevents CLI flag injection).
GIT_BRANCH
string ('')
Regex ^[A-Za-z0-9._/-]+$; rejects .., leading -, leading/trailing /. Ignored for airflow: true and pinned: true projects.
RHEL8, RHEL9, RHEL10, UBUNTU20, UBUNTU22
booleanParam (false)
At least one must be true.
*_IP (5 fields)
string ('')
Checked only if corresponding OS box is true. Rejects URLs (://), CIDR (/), lists (,), and non-IPv4 octets > 255.
SSH_PEM
text ('')
Optional if Jenkins credential hive-cluster-ssh-key exists. When provided: must contain BEGIN, END, and PRIVATE KEY; written via base64Encode + set +x + umask 077 + chmod 600; validated with ssh-keygen -P "" -y -f .build-ssh-key (rejects encrypted/corrupt keys).
SSH_USER
string (acceldata)
Regex ^[A-Za-z0-9._-]+$.
SSH_PORT
string (22)
Digits only, range 1..65535.
6. Minute-by-Minute Execution Flow
6.1 Initialization on usdc_runner
deleteDir() wipes the Jenkins workspace to ensure no stale XMLs, keys, or Allure JSONs remain.
Three sh blocks decode END_HIVE_CI_B64, END_HIVE_CI_B64_2, END_HIVE_CI_B64_3 into hive-ci.sh; a fourth decodes END_ALLURE_B64 into allure_from_surefire.py; both are chmod 755.
Check Jenkins executor verifies bash, ssh, scp, python3, tar, and base64.
Validate parameters constructs the Cartesian list combos = selectedProjects × selectedOs and sets currentBuild.description (e.g., rhel8 10.100.11.13 clickhouse-upstream-25-5-4-38 v25.5.4.38-stable).
Prepare SSH key writes .build-ssh-key (chmod 600) from SSH_PEM or falls back to sshUserPrivateKey(credentialsId: 'hive-cluster-ssh-key').
6.2 Per-Combo Stages (timeout(24h) per combo)
Stage 1: Prepare SSH (hive-ci.sh connect)
Copies .build-ssh-key into $STATE_DIR/ssh-key (chmod 600) and creates empty $STATE_DIR/known_hosts.
Probes ssh -G -o StrictHostKeyChecking=accept-new localhost; falls back to StrictHostKeyChecking=no on older OpenSSH.
Verifies SSH connectivity (true) with ConnectTimeout=20, ServerAliveInterval=30, ServerAliveCountMax=20, IdentitiesOnly=yes, BatchMode=yes.
Computes REMOTE_ROOT="$HOME/hive-ci-jenkins/<BUILD_TAG>/<PROJECT>-<OS>".
Creates $REMOTE_ROOT/results and uploads hive-ci.sh and job.env (which automatically sources $REMOTE_ROOT/tools-env.sh once it exists).
Stage 2: Check OS (remote-check-os)
Reads /etc/os-release (ID, VERSION_ID, ID_LIKE, PRETTY_NAME) and saves output to results/os-check.txt.
RHEL 8/9/10: Matches major version (VERSION_ID%%.*) AND ID/ID_LIKE containing rhel, centos, rocky, almalinux, or ol. Non-rhel clones (e.g., Rocky Linux 8.10) log WARN ... (accepted as the RHEL 8 target).
Ubuntu 20/22: Requires exact ID=ubuntu and VERSION_ID="20.04" or "22.04".
Any mismatch aborts the combo before touching the host.
Stage 3: Install tools if missing (remote-bootstrap-tools)
Acquires an exclusive lock on ~/hive-ci-tools/.bootstrap.lock via flock 9 (for Java/Maven, Airflow, and JupyterHub) so concurrent builds never race on downloads:

Java / Maven / Gradle components:
Checks current java major version (handles Java 8's 1.8.0_x format via java_major_of). If mismatched, reuses ~/hive-ci-tools/jdk-<major> or downloads latest GA Temurin JDK from api.adoptium.net (x64 or aarch64).
Checks mvn version (skipped when REQUIRED_MAVEN_VERSION is empty, e.g., Gravitino). Reuses ~/hive-ci-tools/apache-maven-<ver> or downloads from archive.apache.org and verifies SHA-512.
Ensures git is present: checks PATH → tries sudo -n dnf/yum/apt-get install -y git → falls back to static Git 2.56.0 (x86_64) verified against SHA-256 aa81cc80b721cf288eecd74032b34433a00fd3702c9731e19f2896d49db818b4.
Airflow components (airflow_bootstrap_tools):
For ODP flavor: runs airflow_prereqs() checking C/C++ compiler + Kerberos, LDAP, SASL, OpenSSL, libffi headers (required) and XML/xmlsec/ODBC headers (optional); installs via sudo -n if available or fails early with exact dnf/apt-get command.
Installs pinned uv 0.13.9 (SHA-256 verified for x86_64 and aarch64) under ~/hive-ci-tools/uv-0.13.9.
Installs managed Python (3.11 for 2.8.3, 3.12 for 3.2.2) under ~/hive-ci-tools/uv-python with airflow_net_retry.
JupyterHub components (jupyterhub_bootstrap_tools):
Installs pinned uv 0.13.9, managed Python 3.12, and pinned Node.js v24.22.3 (SHA-256 verified for linux-x64 and linux-arm64, requires xz).
ClickHouse (clickhouse_bootstrap_tools):
Ensures git. Calls clickhouse_find_clang (searches clang-19, clang for major >= 19).
If absent, install_pinned_clang checks >= 3 GiB free (3145728 KB), downloads micromamba 2.10.0-0 (SHA-256 701f39c06f8e6a670a0e186c8479b9e5c0502a2f0cda6cef65d83bdd2875e8bd), and runs micromamba create (or install if conda-meta/ already exists) from conda-forge --override-channels with clang=19.1.7, clangxx=19.1.7, and lld=19.1.7 into ~/hive-ci-tools/clang-19.1.7-env.
Actively probes clang-19 --version and surfaces ldd ... not found errors immediately.
Verifies host-provided tools: cmake, ninja, python3, git, nasm, yasm, gawk.
Every bootstrap path writes an isolated $REMOTE_ROOT/tools-env.sh (umask 077).
Stage 4: Verify tools (remote-verify-tools)
Confirms every required binary and exact version on the active SSH PATH (including confirming Maven itself is running under REQUIRED_JAVA_MAJOR).
Records results/environment.properties (hostname, IP, OS, project, tool versions).
Stage 5: Checkout source (remote-checkout)
Runs git clone --single-branch --depth 1 --branch "$REPO_REF" "$REPO_URL" "$REMOTE_ROOT/source" (retried once after 5s on failure).
Records results/source.properties (repository, ref, commit).
ODP Hive post-checkout patches (applied only to odp-upstream-hive):
patch_odp_assert_not_null: qualifies bare assertNotNull(insertMessage.getFiles()) → Assert.assertNotNull(...) in TestDbNotificationListener.java.
patch_odp_qtest_guice: rewrites unpublished 4.1.0.3.3.6.6-SNAPSHOT → 4.1.0 for guice, guice-multibindings, guice-servlet in itests/qtest/pom.xml.
patch_odp_junit_platform: pins JUnit Platform 1.11.2 + Jupiter Engine 5.11.2 in root <dependencyManagement> so Surefire 3.5.1 can discover tests.
patch_odp_metastore_surefire: adds direct <scope>test</scope> JUnit Platform 1.11.2 deps to standalone-metastore/metastore-server/pom.xml (nearest-dependency win without breaking hive-shims-common / hive-testutils compile classpaths).
ClickHouse post-checkout submodules:
clickhouse_submodules: git submodule update --init --recursive --depth 1 --jobs 8 (all 124 submodules, retried once after 5s).
Stage 6: Run tests (remote-build) — Component-Specific Recipes
ODP Hive (odp-upstream-hive):
Writes odp-settings.xml (odp-staging-central + odp-staging-release) and surefire-excludes.txt (excludes Docker DB tests **/dbinstall/**/*.java and **/TestSchemaToolForMetastore.java).
Pins external ODP deps (hadoop, zookeeper, tez, hbase, kafka, kudu, druid) to 3.3.6.6-1011 and druid.guice.version=4.1.0; keeps Hive's own modules on reactor SNAPSHOT.
Phase 1: clean install -DskipTests across the 55-module reactor.
Phase 2: walks odp_reactor_poms() depth-first (skipping <profiles> / itests) and runs -N -f <module>/pom.xml -DskipTests=false -Dmaven.test.failure.ignore=true test one module at a time. A Surefire JVM crash in one module is logged and cannot skip downstream modules (protecting ql's ~99k tests).
Apache Hive (hive-upstream):
Same surefire-excludes.txt and -Xmx2g.
Phase 1: clean install -DskipTests (populates hive-exec in local repo).
Phase 2: install (no clean) with -DskipTests=false -Dmaven.test.failure.ignore=true --fail-at-end.
Pinot (pinot-odp, pinot-upstream):
Dynamically parses <jdk.version> and <maven.version> from checked-out pom.xml and re-bootstraps/re-verifies tools before building.
Single pass: mvn -T 4 -B -ntp -fn clean install -Dmaven.buildNumber.skip=true -DskipTests=false -Dmaven.test.failure.ignore=true -DSKIP_INTEGRATION_TESTS=false with MAVEN_OPTS="-Xms512m -Xmx6g".
pinot-odp adds --settings=odp-settings.xml and -Dodp.release.version=3.3.6.6-1011.
HBase (hbase-odp, hbase-upstream):
Writes per-run hbase-settings.xml mirroring central → https://repo1.acceldata.dev/repository/odp-central/.
hbase-odp adds -Dzookeeper.version=3.8.4.
Phase 1: install -DskipTests (puts test-jars into ~/.m2 so -rf retries work).
Phase 2: test -P runSmallTests -DskipTests=false -Dmaven.test.failure.ignore=true --fail-at-end.
Airflow (airflow-{odp,upstream}-{2-8-3,3-2-2}):
Writes 1 to results/build-exit-code upfront; verifies __version__ in __init__.py.
Prepares constraints (odp/constraints-*.txt with ODP pin denylist stripped, or Apache GitHub tag constraints).
ODP 2.8.3 special handling: odp/constraints-3.11.txt is self-contradictory (cryptography==48.0.1 vs cffi==1.16.0, etc.); runs uv pip compile using constraints as preferences, records every moved pin to results/constraint-overrides.txt, installs resolved set, and holds editable install to constraints-step2.txt. Adds numpy and deltalake (upstream also adds google,cncf.kubernetes extras).
3.2.2 workspace handling: Strips only workspace source pins (airflow-core, task-sdk, devel-common, shared/*), installs them editable with --no-sources so providers stay at pinned released versions. For ODP 3.2.2, installs odp-airflow-ranger-auth-manager with --no-deps.
Runs uv pip check, saves installed-packages.txt & pip-list.txt, verifies import airflow version, detects pytest-cov for coverage.xml.
Executes TZ=UTC AIRFLOW__CORE__LOAD_EXAMPLES=False pytest <paths> --skip-db-tests -p no:cacheprovider -q --junitxml=....
For ODP 3.2.2: runs airflow db migrate (SQLite under AIRFLOW_HOME), deselects AIRFLOW_KNOWN_BROKEN_TESTS (currently test_list_filtering_asks_ranger_instead_of_fab due to FAB 3.6.4 user.perms), emits skipped JUnit XML (TEST-airflow-3.2.2-odp-not-run.xml), and runs Ranger auth tests.
Writes not-run.txt and final build-exit-code.
Maven Upstream Components (celeborn-upstream-*, flink-upstream-*):
Per-run component-settings.xml mirroring central → https://repo1.acceldata.dev/repository/odp-central/.
Default module for Flink is flink-core (overrideable via COMPONENT_TEST_MODULES).
Phase 1: clean install -DskipTests (with -pl <modules> -am if scoped).
Phase 2: test -DskipTests=false -Dmaven.test.failure.ignore=true --fail-at-end.
Runs component_collect_reports (collects target/surefire-reports, target/test-reports, build/test-results/test) and component_count_tests (fails build if 0 <testcase entries).
Gravitino (gravitino-upstream-1-3-0):
Runs ./gradlew --no-daemon --console=plain --continue -PskipWeb=true -PskipITs -PskipDockerTests=true <tasks> (default test).
Collects reports and enforces component_count_tests > 0.
JupyterHub (jupyterhub-upstream-5-2-1, 5-5-0):
Verifies version from [project] table in pyproject.toml (not _version.py, which computes __version__).
Creates Python 3.12 venv with uv, installs -e .[test], runs npm install in repo and installs configurable-http-proxy into $REMOTE_ROOT/node-tools.
Runs pytest jupyterhub/tests -p no:cacheprovider -q --junitxml=... and checks component_count_tests > 0.
ClickHouse (clickhouse-upstream-25-5-4-38):
Writes 1 to results/build-exit-code upfront (commit c89b041).
Configures with cmake -S src -B build -G Ninja -DCMAKE_C_COMPILER=$CH_CC -DCMAKE_CXX_COMPILER=$CH_CXX -DENABLE_TESTS=1 -DCOMPILER_CACHE=disabled.
Compiles cmake --build build --target unit_tests_dbms -j $(nproc).
Runs unit_tests_dbms --gtest_output=xml:... (plus optional --gtest_filter=... with :-joined COMPONENT_TEST_MODULES).
Records real gtest exit code into results/build-exit-code and enforces component_count_tests > 0.
Stage 7: Collect reports (pack + allure_from_surefire.py)
remote_pack copies all TEST-*.xml from */surefire-reports/* and */failsafe-reports/* under source/, tars results/ to results.tgz, and phase_pack copies and extracts it into $LOCAL_RESULTS.
Jenkins writes combo.properties (project_id, project_label, os_id, os_label, cluster_ip, repo_url, repo_ref).
allure_from_surefire.py parses all TEST-*.xml, generates Allure 2 *-result.json with labels (parentSuite=project, suite=os, subSuite=classname, host=ip), and evaluates pass/fail via a strict priority order:
Empty exit code → BUILD_NOT_RUN (exit 1)
No XML files → BUILD_FAILED (if exit != 0) or NO_TEST_REPORTS (if exit == 0) (exit 1)
Exit code != 0 → BUILD_FAILED (exit 1)
failed > 0 or errors > 0 → TESTS_FAILED (exit 1)
total == 0 → NO_TEST_REPORTS (exit 1)
Otherwise → PASSED (exit 0)
Stage 8: Cleanup & post { always }
finally block runs hive-ci.sh cleanup whenever SSH connected: deletes $REMOTE_ROOT on the target (keeping ~/hive-ci-tools and ~/.m2 caches intact) and deletes local key/state files.
post { always } scrubs .build-ssh-key and run/*, publishes JUnit (results/**/TEST-*.xml), archives results/**, and runs the Jenkins Allure plugin only when allure-results/*-result.json exists.
7. Optimisations & Reliability Hardening Implemented
7.1 Concurrency, Caching & Isolation
True Concurrent Execution: usdc_runner (8 executors) can run separate component builds simultaneously on the same target IP without interfering with each other.
Per-Build tools-env.sh: Rather than mutating ~/.bashrc or global symlinks, every run writes its own $REMOTE_ROOT/tools-env.sh. A Java 8 HBase build and a Java 17 Hive build run side-by-side on one host safely.
Persistent Shared Tool Cache with flock: JDKs, Maven, static Git, uv, Python builds, Node.js, and conda-forge Clang/LLD persist under ~/hive-ci-tools/. flock 9 on .bootstrap.lock prevents download races; subsequent builds skip multi-minute downloads completely.
Isolated Maven Local Repositories: ~/.m2/hive-ci/<PROJECT> isolates Hive, Pinot, Celeborn, and Flink dependency trees (HBase intentionally retains ~/.m2/repository).
7.2 Network & Rate-Limit (HTTP 429) Resilience
Removal of -U Flag: Dropped Maven -U (which forced metadata re-checks on Maven Central and caused HTTP 429 failures in early builds #9/#10).
Acceldata Maven Central Mirror: Per-run --settings (write_central_mirror_settings) redirects central → https://repo1.acceldata.dev/repository/odp-central/ for HBase, Celeborn, and Flink without altering the target host's ~/.m2/settings.xml.
Corrupt Artifact Purge (purge_repo_failures): Before every Maven attempt, deletes *.lastUpdated, *.part, any .pom file whose first 400 bytes do not contain <project (catches saved HTML 429/503 error pages), and stale bad Guice snapshot dirs.
Smart 429 Retry & Module Resume (run_maven_phase): Retries only on HTTP 429 / Too Many Requests up to 4 attempts (0s, 60s, 180s, 300s). Automatically strips clean and extracts -rf :<module> from the log so multi-hour builds resume instead of restarting.
Selective Python Network Retry (airflow_net_retry): Retries up to 4 times (30s, 60s, 90s) strictly on transient transport errors (timeouts, resets, DNS, 502/503/504) while failing fast on real dependency/compile errors. Tuned UV_HTTP_TIMEOUT=180, UV_HTTP_RETRIES=8, UV_CONCURRENT_DOWNLOADS=8.
7.3 Build Speed, Memory & Fault Containment
Two-Phase Install-Then-Test: Hive, HBase, Celeborn, and Flink install all reactor artifacts (including test jars) before running tests so -rf resumes and cross-module test dependencies (like hive-exec in ql) succeed.
ODP Hive Per-Module Isolation (-N): Iterating across the 55 reactor POMs individually ensures a Surefire crash in one module never skips the remaining modules.
Memory Tuning to Prevent Exit 137 (OOM Kill): Maven heap capped at -Xmx2g for Hive/HBase/Celeborn/Flink (leaves headroom for forked 2g test JVMs); -Xms512m -Xmx6g + -T 4 for Pinot.
Shallow Clones & Parallel Submodules: --single-branch --depth 1 for all repos; --recursive --depth 1 --jobs 8 for ClickHouse's 124 submodules.
Console Streaming Filter (run_logged_maven): Pipes full output to maven-build.log while streaming only line-buffered build progress, reactor summaries, Tests run:, and [ERROR] lines to Jenkins console—preventing multi-hundred-MB console logs while recording exact Maven exit status before the pipe.
Targeted Exclusions: Docker-requiring DB tests excluded for Hive (surefire-excludes.txt) and Gravitino (-PskipWeb=true -PskipITs -PskipDockerTests=true); Flink defaults to flink-core; ClickHouse passes -DCOMPILER_CACHE=disabled to bypass missing ccache/sccache fatal CMake errors.
7.4 OS Compatibility, Diagnostics & Security
RHEL 8 glibc 2.28 Compatibility for ClickHouse: Replaced official LLVM 19.1.7 tarball (requires GLIBC_2.29 / GLIBCXX_3.4.26) with conda-forge clang=19.1.7, clangxx=19.1.7, and lld=19.1.7 via micromamba, enabling native compilation and linking of ClickHouse 25.5 on Rocky/RHEL 8.
Actionable Diagnostics Under set -e: install_pinned_clang and clickhouse_check_tools explicitly probe clang-19 --version and ldd with || true guards so set -e never swallows diagnostic messages when grep returns 1.
Cryptographic Pinning & Key Hygiene: SHA-512 verification for Maven; SHA-256 verification for static Git, uv, Node.js, and micromamba. SSH keys never echoed (set +x), stored 0600 under umask 077, and wiped in both finally and post { always }.
Zero-Test Protection: Both component_count_tests and allure_from_surefire.py reject runs that exit 0 without producing actual <testcase> XML entries.
8. Operational Runbook (Development & Deployment)
Because Unit_test_Pipeline uses an inline script in Jenkins, pushing to Git alone does not update Jenkins. Follow this exact workflow for any change to scripts/hive-ci.sh:

Validate scripts/hive-ci.sh locally:

cd "/Users/Sonal J/odp_hiveupstream"
bash -n scripts/hive-ci.sh
bash scripts/hive-ci.sh self-test   # must print: self-test-ok
Regenerate the 3 Base64 chunks inside Jenkinsfile:
Encode scripts/hive-ci.sh with 76-character line width.
Split into END_HIVE_CI_B64, END_HIVE_CI_B64_2, END_HIVE_CI_B64_3 keeping every single chunk strictly < 65,535 bytes (currently ~46 KB per chunk).
Always verify byte-for-byte round-trip decoding against scripts/hive-ci.sh.
Validate Jenkinsfile Groovy syntax (Groovy 2.4.21, matching Jenkins CPS):
Strip @NonCPS lines into a scratch copy and parse with Groovy 2.4.21 (groovy.ui.GroovyMain + GroovyCodeSource / CompilationUnit).
Commit locally (and push to origin when ready).
Upload to Jenkins config.xml:
Fetch GET /job/Unit_test_Pipeline/configure with a cookie jar (-c /tmp/jk_cookies.txt) and extract data-crumb-value.
Fetch GET /job/Unit_test_Pipeline/config.xml, replace <script>...</script> with XML-escaped Jenkinsfile content.
POST /job/Unit_test_Pipeline/config.xml with -b /tmp/jk_cookies.txt, -H "Jenkins-Crumb: <crumb>", -H "Content-Type: text/xml; charset=UTF-8" (expect HTTP 200).
Re-fetch config.xml and verify unescaped <script> equals committed Jenkinsfile.
Registering New Parameters: Whenever parameters { ... } changes, Jenkins UI does not display new checkboxes until one build executes and reaches the parameters block.
Note on Rebuild vs Build with Parameters: Jenkins "Rebuild" replays the old build's stored script, not the newly saved config.xml. Always trigger fresh runs via Build with Parameters (POST /buildWithParameters).
9. Current Status, Known Gaps & Immediate Next Steps
9.1 Component Verification Status on feature/upstream-components-enable
Component	Current Status	Notes / Latest Build Evidence
Hive (ODP & Upstream), Pinot (ODP & Upstream), HBase (ODP & Upstream), Airflow (2.8.3 & 3.2.2, ODP & Upstream)
Implemented & previously validated on main / earlier builds
Unchanged by feature/upstream-components-enable.
ClickHouse 25.5.4.38
Compiles & runs gtests; blocked on target IPv6
Build #66 compiled all 14,502 targets (2h45m), passed 506/507 gtests, then exited in CoordinationTest/0.TestSummingRaft1 (Address family not supported by protocol [system:97]). Exit-code reporting bug fixed in c89b041 (not yet uploaded to Jenkins).
Celeborn 0.6.2 / 0.6.3
Mirror fix committed (c5ceb9f); needs re-run
Build #44 hit Maven Central 429 on regex-profile-activator; fixed via Acceldata mirror, not yet re-tested.
JupyterHub 5.2.1 / 5.5.0
Version check fixed (5cae06d); needs re-run
Build #50 failed version check on _version.py; fixed to read pyproject.toml, not yet re-tested.
Flink 1.19.1 / 2.2.1
Implemented with Central mirror; not yet run
Ready to test sequentially.
Gravitino 1.3.0
Implemented; not yet run
Gradle wrapper build; check whether Maven Central rate-limiting affects Gradle resolution on 10.100.11.13.
9.2 Known Technical Gaps to Fix
Enable IPv6 on target 10.100.11.13 (for ClickHouse Keeper tests):

cat /proc/cmdline | tr ' ' '\n' | grep ipv6   # must NOT contain ipv6.disable=1
sysctl -w net.ipv6.conf.all.disable_ipv6=0 net.ipv6.conf.default.disable_ipv6=0 net.ipv6.conf.lo.disable_ipv6=0
printf 'net.ipv6.conf.all.disable_ipv6=0\nnet.ipv6.conf.default.disable_ipv6=0\nnet.ipv6.conf.lo.disable_ipv6=0\n' > /etc/sysctl.d/99-ipv6.conf
ip -6 addr show lo   # verify ::1 is present
Missing build-exit-code in gravitino_build() and jupyterhub_build(): Like ClickHouse before c89b041, these two functions do not write $results/build-exit-code, so allure_from_surefire.py will classify them as BUILD_NOT_RUN instead of PASSED/BUILD_FAILED. Add printf '1\n' > "$results/build-exit-code" at start and printf '%s\n' "$rc" > "$results/build-exit-code" after the test command (matching clickhouse_build and airflow_build).
Sync c89b041 (and the Gravitino/JupyterHub exit-code fix) to Jenkins config.xml and push feature/upstream-components-enable to origin.
Create Jenkins Credential hive-cluster-ssh-key: Currently missing from the global credential store (caused builds #58, #59, #61, #63, #65 to fail when triggered via API without SSH_PEM). Create as SSH Username with private key (ID: hive-cluster-ssh-key, username acceldata, global scope) using a freshly generated key pair.
ClickHouse Host Prerequisites: cmake, ninja, python3, nasm, yasm, and gawk were installed manually on 10.100.11.13; the pipeline currently auto-installs only clang/clang++/lld 19.1.7 and git. Any fresh RHEL host will need those packages installed or added to clickhouse_bootstrap_tools.
Optional Disk Cleanup on 10.100.11.13: Remove obsolete ~/hive-ci-tools/llvm-19.1.7 (~1.6 GB left over from the superseded official LLVM tarball attempt).
9.3 Security Remediation Checklist (Action Required)
Rotate SSH Key: An SSH private key was pasted in plain text during troubleshooting. Generate a new key pair, install the new public key in /home/acceldata/.ssh/authorized_keys on 10.100.11.13, remove the exposed public key, and store the new private key in Jenkins credential hive-cluster-ssh-key.
Rotate Jenkins Password: The contributor account password was shared in plain text during troubleshooting. Change it and issue a scoped Jenkins API token for any REST automation.
9.4 Recommended Validation Sequence After Fixes
Sync Jenkinsfile to Jenkins + configure hive-cluster-ssh-key + enable IPv6 on 10.100.11.13.
Trigger and verify one component per build sequentially:
CLICKHOUSE_UPSTREAM_25_5_4_38 (confirm all ~11,398 gtests complete + Allure report generated)
CELEBORN_UPSTREAM_0_6_2 and CELEBORN_UPSTREAM_0_6_3
JUPYTERHUB_UPSTREAM_5_2_1 and JUPYTERHUB_UPSTREAM_5_5_0
FLINK_UPSTREAM_1_19_1 and FLINK_UPSTREAM_2_2_1
GRAVITINO_UPSTREAM_1_3_0
Separately, in the acceldata-io/test-utilities repository/job (build #131), add pytest-timeout and a bounded stage timeout (e.g., 4 hours) so hung JupyterHub pytest runs cannot stall for 13+ hours.