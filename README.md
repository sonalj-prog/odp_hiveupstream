# odp_hiveupstream

Multi-OS Jenkins CI for Acceldata ODP and Apache upstream builds of **Hive**, **Pinot**, and **HBase**.

One Jenkins job (`Unit_test_Pipeline`) takes a component, a Git branch, an operating system, and the IP of the machine to test on. It connects to that machine over SSH, installs the Java and Maven that the component needs, checks out the branch, builds it, runs the tests, and publishes JUnit and Allure reports.

Job page: <http://95.216.35.136:8080/job/Unit_test_Pipeline/>

## Components

Each component has its own checkbox. Check one or more, and each gets the Java and Maven it needs. There are no Java or Maven fields on the form.

| Checkbox | Repository | Default branch | Java | Maven |
|---|---|---|---|---|
| `ODP_UPSTREAM_HIVE` | `https://github.com/acceldata-io/hive.git` | `ODP-main` | 17 | 3.9.16 |
| `HIVE_UPSTREAM` | `https://github.com/apache/hive.git` | `rel/release-4.1.0` | 17 | 3.9.16 |
| `PINOT_ODP` | `https://github.com/acceldata-io/pinot.git` | `ODP-main` | 17 | 3.9.12 |
| `PINOT_UPSTREAM` | `https://github.com/apache/pinot.git` | `master` | 25 | 3.10.0 |
| `HBASE_ODP` | `https://github.com/acceldata-io/hbase.git` | `ODP-main` | 8 | 3.9.6 |
| `HBASE_UPSTREAM` | `https://github.com/apache/hbase.git` | `branch-2.6` | 8 | 3.9.6 |
| `AIRFLOW_ODP_2_8_3` | `https://github.com/acceldata-io/airflow.git` | `ODP-main` | - | - |
| `AIRFLOW_ODP_3_2_2` | `https://github.com/acceldata-io/airflow.git` | `ODP-main-3.2.2` | - | - |
| `AIRFLOW_UPSTREAM_2_8_3` | `https://github.com/apache/airflow.git` | tag `2.8.3` | - | - |
| `AIRFLOW_UPSTREAM_3_2_2` | `https://github.com/apache/airflow.git` | tag `3.2.2` | - | - |
| `CELEBORN_UPSTREAM_0_6_2` | `https://github.com/apache/celeborn.git` | tag `v0.6.2` | 8 | 3.9.9 |
| `CELEBORN_UPSTREAM_0_6_3` | `https://github.com/apache/celeborn.git` | tag `v0.6.3` | 8 | 3.9.9 |
| `CLICKHOUSE_UPSTREAM_25_5_4_38` | `https://github.com/ClickHouse/ClickHouse.git` | tag `v25.5.4.38-stable` | - | - (CMake, clang 19+) |
| `FLINK_UPSTREAM_1_19_1` | `https://github.com/apache/flink.git` | tag `release-1.19.1` | 8 | 3.8.6 |
| `FLINK_UPSTREAM_2_2_1` | `https://github.com/apache/flink.git` | tag `release-2.2.1` | 17 | 3.8.6 |
| `GRAVITINO_UPSTREAM_1_3_0` | `https://github.com/apache/gravitino.git` | tag `v1.3.0` | 17 | - (Gradle wrapper) |
| `JUPYTERHUB_UPSTREAM_5_2_1` | `https://github.com/jupyterhub/jupyterhub.git` | tag `5.2.1` | - | - (Python 3.12, Node.js 24) |
| `JUPYTERHUB_UPSTREAM_5_5_0` | `https://github.com/jupyterhub/jupyterhub.git` | tag `5.5.0` | - | - (Python 3.12, Node.js 24) |

For the Pinot components the Java and Maven versions are read from `jdk.version` and `maven.version` in the `pom.xml` of the branch that is checked out, so a different branch brings its own toolchain.

If the Java or Maven version is not already on the target, the pipeline downloads it into `~/hive-ci-tools` for the SSH user. Java comes from Eclipse Temurin (`api.adoptium.net`). Maven comes from `archive.apache.org` and its SHA-512 checksum is verified. Git is installed with the OS package manager (`dnf`, `yum`, or `apt-get`, through `sudo -n`) or, if that is not possible, from a checksum-verified source archive, and only when it is missing. The target needs outbound HTTPS. Downloaded JDKs and Maven are reused by later builds and never deleted, and a lock stops two builds from downloading the same one at the same time.

## Build parameters

| Parameter | Meaning |
|---|---|
| `ODP_UPSTREAM_HIVE`, `HIVE_UPSTREAM`, `PINOT_ODP`, `PINOT_UPSTREAM`, `HBASE_ODP`, `HBASE_UPSTREAM` | Components to build and test |
| `AIRFLOW_ODP_2_8_3`, `AIRFLOW_ODP_3_2_2`, `AIRFLOW_UPSTREAM_2_8_3`, `AIRFLOW_UPSTREAM_3_2_2` | Airflow version to build and test. Each one is its own run with its own virtualenv |
| `AIRFLOW_TEST_PATHS` | Airflow only: unit test paths relative to the source root, for example `tests/utils`. Empty uses the default subset of the selected version |
| `GIT_BRANCH` | Branch to check out for every checked component. Empty uses the default branch in the table above |
| `RHEL8`, `RHEL9`, `RHEL10`, `UBUNTU20`, `UBUNTU22` | Operating systems to run on |
| `RHEL8_IP`, `RHEL9_IP`, `RHEL10_IP`, `UBUNTU20_IP`, `UBUNTU22_IP` | IP of the machine for each OS. A checked OS with an empty IP fails validation before anything runs |
| `SSH_PEM` | Private key (full PEM, including the BEGIN and END lines) for the typed IP |
| `SSH_USER` | SSH user, default `acceldata` |
| `SSH_PORT` | SSH port, default `22` |

Example, Apache HBase on one RHEL 8 host:

| Parameter | Value |
|---|---|
| `HBASE_UPSTREAM` | checked |
| `GIT_BRANCH` | empty (uses `branch-2.6`) |
| `RHEL8` | checked |
| `RHEL8_IP` | `10.100.11.31` |
| `SSH_USER` / `SSH_PORT` | `acceldata` / `22` |
| `SSH_PEM` | the private key |

## Running several components at once

Start a separate build for each component. Builds do not wait for each other, so Hive, Pinot, and HBase can all run together:

- build N: `ODP_UPSTREAM_HIVE`
- build N+1: `PINOT_ODP`
- build N+2: `HBASE_ODP`

The job allows concurrent builds and the `usdc_runner` agent has 8 executors. Each build gets its own Jenkins workspace and its own remote work directory (`~/hive-ci-jenkins/<job>-<build>/<component>-<os>`). Each build also keeps its own Java and Maven `PATH` file inside that directory, so a Java 8 build and a Java 17 build on the same host never change each other's tools. Each component uses its own Maven repository under `~/.m2/hive-ci/<component>`, except HBase, which uses the default `~/.m2` (see below).

Checking several components in one build also works, but they then run one after another.

Running several heavy builds on one machine needs enough memory. Maven heaps are 2 GB for Hive and HBase and 6 GB for Pinot, plus the test JVMs. If a build ends with exit code 137 the machine ran out of memory. Run the components on different IPs, or one at a time.

## What a build does

The Jenkins agent `usdc_runner` only launches the work. The OS under test is the machine at the typed IP, and the build stops unless `/etc/os-release` matches the OS you checked.

For each component and OS:

1. Check the Jenkins agent has `bash`, `ssh`, `scp`, `python3`, `tar`, `base64`
2. Validate the parameters
3. Load the SSH key from `SSH_PEM` (the key is not printed and the file is deleted afterwards)
4. Connect to the typed IP
5. Check `/etc/os-release`
6. Install Java, Maven, and Git if missing
7. Verify Java, Maven, and Git
8. Clone the branch (`git clone --single-branch --depth 1 --branch <branch>`)
9. Build and run the tests (component-specific, below)
10. Copy the Surefire and Failsafe XML reports back to Jenkins
11. Delete the remote work directory

A build is not marked passed when no test report was produced or when any test failed.

### Hive (`ODP_UPSTREAM_HIVE`, `HIVE_UPSTREAM`)

Both run the default 55-module unit-test reactor. The `itests` profile stays off. Docker schema tests (`dbinstall` and `TestSchemaToolForMetastore`) are excluded because the target has no Docker.

- **Apache Hive**: two phases. Phase 1 is `clean install -DskipTests`, which puts every jar, including `hive-exec`, in the local repository. Phase 2 is `install` without `clean`, with tests on and `--fail-at-end`.
- **ODP Hive**: first `clean install -DskipTests` for all modules. Then the tests are run one module at a time (`-N -f <module>/pom.xml test`) with `-Dmaven.test.failure.ignore=true`. A crash in one module's test run is logged and the next module still runs, so the dependents of a broken module are not skipped.
- Maven heap `-Xmx2g`. `-U` is not used. Failed-download markers are removed before each attempt, and a phase that fails with HTTP 429 is retried up to three more times, resuming at the module Maven names.

ODP Hive needs these adjustments, applied after checkout and only for ODP:

- ODP-main asks for unpublished `3.3.6.6-SNAPSHOT` Hadoop, ZooKeeper, Tez, HBase, Kafka, Kudu, and Druid artifacts. The build pins them to the published `3.3.6.6-1011` release and resolves them from `odp-staging-central` and `odp-staging-release` at `https://repo1.acceldata.dev/repository/`. Hive's own modules stay on the reactor SNAPSHOT.
- One bare `assertNotNull` in `TestDbNotificationListener` (`itests/hcatalog-unit`) is written as `Assert.assertNotNull`, so test compilation does not fail.
- `itests/qtest` requests Guice `4.1.0.3.3.6.6-SNAPSHOT`, which does not exist. Those three versions are rewritten to `4.1.0`, the version Apache Hive uses.
- JUnit Platform `1.11.2` is pinned in the root `dependencyManagement` and as test dependencies of Hive Metastore Server, so Surefire `3.5.1` can discover tests there.

### Pinot (`PINOT_ODP`, `PINOT_UPSTREAM`)

One Maven pass:

```
mvn -T 4 -B -ntp -fn clean install \
  -Dmaven.repo.local=$HOME/.m2/hive-ci/<component> \
  -Dmaven.buildNumber.skip=true \
  -DskipTests=false -Dmaven.test.skip=false \
  -Dmaven.test.failure.ignore=true \
  -DSKIP_INTEGRATION_TESTS=false
```

The Maven heap is `-Xms512m -Xmx6g`. `-fn` lets the run continue past a failed module.

`PINOT_ODP` also uses `--settings` with the Acceldata repositories and `-Dodp.release.version=3.3.6.6-1011`, so the Hadoop, ZooKeeper, Kafka, Spark, and Flink dependencies resolve to the published release instead of the missing `3.3.6.6-SNAPSHOT`.

### HBase (`HBASE_ODP`, `HBASE_UPSTREAM`)

Two Maven runs, with the `runSmallTests` profile. The first one uses `install`, not `package`, so every module jar (including the test jars) is in `~/.m2`. If Maven Central answers HTTP 429 during the test run, the retry resumes at the failed module (`-rf`) and finds the sibling modules there. Before each attempt the `*.lastUpdated` failure markers in `~/.m2/repository` are removed so the failed download is tried again.

```
mvn -B -V -ntp -Dfile.encoding=UTF-8 [-Dzookeeper.version=3.8.4] -DskipTests install

mvn -B -V -ntp -Dfile.encoding=UTF-8 [-Dzookeeper.version=3.8.4] \
  -DskipTests=false -Dmaven.test.failure.ignore=true --fail-at-end \
  -P runSmallTests test
```

`-Dzookeeper.version=3.8.4` is added for `HBASE_ODP` only. ODP HBase asks for a `3.8.4.3.3.6.6-SNAPSHOT` ZooKeeper that is not published. Apache HBase does not need it.

HBase downloads through the Acceldata mirror of Maven Central, `https://repo1.acceldata.dev/repository/odp-central/`. Maven Central itself rate-limited the target host (HTTP 429) on the first plugin download in build 25, and the mirror avoids that. The build writes a per-run `hbase-settings.xml` with a `central` mirror and passes it with `--settings`. The host's own `~/.m2/settings.xml` is not read or changed for HBase, and HBase uses the default `~/.m2` repository. HBase also defines the profiles `runDevTests` and `runAllTests`. The pipeline runs `runSmallTests`. `hbase_build` reads the environment variables `TEST_PROFILE` and `ODP_ZOOKEEPER_VERSION` if you need a different profile or ZooKeeper version.

### Airflow (`AIRFLOW_ODP_2_8_3`, `AIRFLOW_ODP_3_2_2`, `AIRFLOW_UPSTREAM_2_8_3`, `AIRFLOW_UPSTREAM_3_2_2`)

Check the version you want. Checking 2.8.3 runs only the 2.8.3 flow, and checking 3.2.2 runs only the 3.2.2 flow. The two never share a virtualenv or constraints file.

| Version | Python | Constraints | Source |
|---|---|---|---|
| 2.8.3 (ODP) | 3.11 | `odp/constraints-3.11.txt` with the pin removals from `odp/buildtarball*.sh`, plus `odp/requirements.txt` | `ODP-main` |
| 3.2.2 (ODP) | 3.12 | `odp/constraints-3.12.txt` with the pin removals from `odp/buildtarball*.sh`, plus `odp/requirements.txt`; then the Ranger auth manager with `--no-deps` | `ODP-main-3.2.2` |
| 2.8.3 (upstream) | 3.11 | `constraints-2.8.3/constraints-3.11.txt` from apache/airflow | tag `2.8.3` |
| 3.2.2 (upstream) | 3.12 | `constraints-3.2.2/constraints-3.12.txt` from apache/airflow | tag `3.2.2` |

Steps on the target: install uv 0.13.9 under `~/hive-ci-tools` (checksum verified), install the managed Python (`uv python install`), check that the source reports the selected version, create `venv-airflow-<version>-<flavor>`, install the constraints and the editable source, run `uv pip check`, record `installed-packages.txt`, import `airflow` and check its version, then run the unit tests serially with `--skip-db-tests`.

The unit tests write `results/pytest-reports/TEST-airflow-*.xml` (JUnit, read by Jenkins and Allure) and `coverage.xml` when `pytest-cov` is installed. The results also include `constraints-used.txt`, `airflow-build.log`, `pip-check.txt`, and `not-run.txt`. `not-run.txt` lists what this pipeline does not run: integration, system, and external-service tests, and database-marked tests.

Tests run with `TZ=UTC`, as in Airflow's own CI. Date-based tests that use `time_machine` fail on hosts east of UTC otherwise. For ODP 3.2.2, `airflow db migrate` creates a SQLite metadata DB under `airflow-home` before the Ranger auth manager tests, because some of them call the FAB code that reads the `dag` table.

For 3.2.2, `airflow-core`, `task-sdk`, `devel-common`, and `shared/*` are installed from the checkout with `uv pip install --no-sources`. The providers stay at the released versions in the constraints. The in-tree provider copies on `ODP-main-3.2.2` are older (for example `common-compat` 1.14.1 versus the pinned 1.15.0) and would break `pip check`.

For ODP 2.8.3, `odp/constraints-3.11.txt` contradicts itself (for example `cryptography==48.0.1` needs `cffi>=2`, but `cffi` is pinned to 1.16.0), so no environment can satisfy every pin. The pipeline resolves `odp/requirements.txt` with the constraints as preferences, so every pin is kept wherever it is compatible. Each pin that had to move is listed in `results/constraint-overrides.txt` (about six packages: `boto3`, `botocore`, `s3transfer`, `cryptography`, `pyasn1`, `pyasn1-modules`). The source tree is then installed against exactly that resolved set. The resolved file is saved as `results/odp-resolved-requirements.txt`. Fixing the constraints file in the ODP repo removes the need for this.

For 2.8.3 the tests also need `kubernetes`, `numpy`, `deltalake`, and the Google provider, which the `devel-tests` extra does not install. Upstream installs the `google` and `cncf.kubernetes` extras, ODP already has them in its requirements, and both add `numpy` and `deltalake` under the constraints.

Downloads (uv, Python, packages) are retried up to four times, but only on network errors such as a connection reset or a timeout. Resolution and build errors fail at once.

`AIRFLOW_KNOWN_BROKEN_TESTS` in `scripts/hive-ci.sh` lists tests that cannot pass against the pinned dependencies because the test itself is wrong. Each one is deselected, written to `results/known-failures.txt` and `not-run.txt` with the reason, and reported as a skipped test in JUnit and Allure. The current entry is the ODP test `test_list_filtering_asks_ranger_instead_of_fab`. Its stub `_User` has no `perms` attribute, and `apache-airflow-providers-fab` 3.6.4 reads `user.perms`. Remove the entry once the test is fixed in the ODP repo.

The target needs outbound HTTPS to `pypi.org` and `files.pythonhosted.org` for Airflow.

Java and Maven are not used for Airflow. Git is still required on the target.

## Reports

- JUnit: the build's Test Result page, from the Surefire and Failsafe XML
- Allure: `http://95.216.35.136:8080/job/Unit_test_Pipeline/<build-number>/allure/`
- Archived files: `results/**`, including the Maven log

## Repository layout

| Path | Purpose |
|---|---|
| `Jenkinsfile` | The pipeline. It embeds `scripts/hive-ci.sh` and `scripts/allure_from_surefire.py` as base64, because the job stores its script inline |
| `scripts/hive-ci.sh` | The driver. Local phases run on the Jenkins agent and SSH to the typed IP. `remote-*` phases run on that IP |
| `scripts/allure_from_surefire.py` | Converts the Surefire XML into Allure results and decides pass or fail |

`hive-ci.sh` phases: `connect`, `check-os`, `bootstrap-tools`, `verify-tools`, `checkout`, `build`, `pack`, `cleanup`, and `self-test` (local checks, no network).

The inline job does not read this repository. After you change `scripts/hive-ci.sh`, regenerate its base64 copy inside `Jenkinsfile` and update the job script from `Jenkinsfile`. Jenkins rejects a single Groovy string longer than 65535 characters, so the script is embedded as two halves (`END_HIVE_CI_B64` and `END_HIVE_CI_B64_2`) that are decoded into one file. Split on a 76-character line boundary.

## Administrator requirements

- The `usdc_runner` agent must stay online.
- The OS labels (`rhel8`, `ubuntu22`, and so on) are not used. The OS under test is the machine at the typed IP.
- The SSH user on each target needs outbound HTTPS to GitHub, `api.adoptium.net`, and `archive.apache.org`. ODP builds also need `https://repo1.acceldata.dev/repository/`.
- Paste `SSH_PEM` on the build form, or create the Jenkins credential `hive-cluster-ssh-key` and leave the field empty. Storing the key as a Jenkins credential is safer than a build parameter.
- Do not commit passwords or keys to this repository.
