// Thin Job B: checkout this repo and run the unified orchestrator.
// Does not embed hive-ci.sh as Base64. The legacy remote driver remains at
// scripts/hive-ci.sh until native_ssh is proven on an OS IP.
// SSH uses a Jenkins credential (BasicSSHUserPrivateKey), never an SSH_PEM text parameter.

def validIpv4(String ip) {
    if (!(ip ==~ /^(\d{1,3}\.){3}\d{1,3}$/)) {
        return false
    }
    for (def part : ip.split('\\.')) {
        if ((part as Integer) > 255) {
            return false
        }
    }
    return true
}

pipeline {
    agent none

    options {
        timestamps()
        timeout(time: 48, unit: 'HOURS')
        skipDefaultCheckout()
        buildDiscarder(logRotator(numToKeepStr: '20'))
    }

    parameters {
        // --- Execution Mode ---
        choice(
            name: 'FLAVOR',
            choices: ['upstream', 'odp'],
            description: 'Execution flavor: "upstream" (Apache/upstream tag) or "odp" (acceldata-io fork).'
        )
        string(
            name: 'RELEASE',
            defaultValue: '',
            description: 'ODP release line (e.g. 3.3.6.6). Leave blank to default to 3.3.6.6.'
        )
        string(
            name: 'GIT_BRANCH',
            defaultValue: '',
            description: 'Git branch to checkout for every box you check, except Airflow and the upstream tag components (Celeborn, ClickHouse, Flink, Gravitino, JupyterHub), which always use their tag. Examples: ODP-main, rel/release-4.1.0, master, branch-2.6. Leave this empty to use each component default: ODP-main for Acceldata ODP Hive, ODP Pinot and ODP HBase, rel/release-4.1.0 for Apache Hive, master for Apache Pinot, branch-2.6 for Apache HBase.'
        )

        // --- Core & First-10 Components ---
        booleanParam(name: 'HIVE_4_1_0', defaultValue: false, description: 'Hive (ODP / Upstream 4.0.1 & 4.1.0)')
        booleanParam(name: 'PINOT', defaultValue: false, description: 'Pinot (ODP / Upstream 1.4.0 & master)')
        booleanParam(name: 'HBASE_2_6', defaultValue: false, description: 'HBase (ODP / Upstream 2.6.2 & branch-2.6)')
        booleanParam(name: 'AIRFLOW_2_8_3', defaultValue: false, description: 'Airflow 2.8.3 (Python 3.11)')
        booleanParam(name: 'AIRFLOW_3_2_2', defaultValue: false, description: 'Airflow 3.2.2 (Python 3.12)')
        booleanParam(name: 'CELEBORN_0_6_2', defaultValue: false, description: 'Celeborn 0.6.2 (Java 8, Maven)')
        booleanParam(name: 'CELEBORN_0_6_3', defaultValue: false, description: 'Celeborn 0.6.3 (Java 8, Maven)')
        booleanParam(name: 'FLINK_1_19_1', defaultValue: false, description: 'Flink 1.19.1 (Java 8, Maven)')
        booleanParam(name: 'FLINK_2_2_1', defaultValue: false, description: 'Flink 2.2.1 (Java 17, Maven)')
        booleanParam(name: 'GRAVITINO_1_3_0', defaultValue: false, description: 'Gravitino 1.3.0 (Java 17, Gradle)')
        booleanParam(name: 'JUPYTERHUB_5_2_1', defaultValue: false, description: 'JupyterHub 5.2.1 (Python 3.12, Node 24)')
        booleanParam(name: 'JUPYTERHUB_5_5_0', defaultValue: false, description: 'JupyterHub 5.5.0 (Python 3.12, Node 24)')
        booleanParam(name: 'RANGER_2_5_0', defaultValue: false, description: 'Ranger 2.5.0')
        booleanParam(name: 'RANGER_2_9_0', defaultValue: false, description: 'Ranger 2.9.0')
        booleanParam(name: 'ZOOKEEPER_3_8_4', defaultValue: false, description: 'ZooKeeper 3.8.4')
        booleanParam(name: 'ZOOKEEPER_3_8_6', defaultValue: false, description: 'ZooKeeper 3.8.6')

        // --- Additional ODP & Upstream Components ---
        booleanParam(name: 'HADOOP', defaultValue: false, description: 'Hadoop (HDFS / YARN / MapReduce)')
        booleanParam(name: 'TEZ', defaultValue: false, description: 'Tez')
        booleanParam(name: 'DRUID', defaultValue: false, description: 'Druid')
        booleanParam(name: 'KNOX', defaultValue: false, description: 'Knox')
        booleanParam(name: 'KAFKA', defaultValue: false, description: 'Kafka')
        booleanParam(name: 'KAFKA3_3_7_2', defaultValue: false, description: 'Kafka 3 (3.7.2)')
        booleanParam(name: 'KAFKA3_3_9_2', defaultValue: false, description: 'Kafka 3 (3.9.2)')
        booleanParam(name: 'KAFKA4_4_3_0', defaultValue: false, description: 'Kafka 4 (4.3.0 / 4.3.1)')
        booleanParam(name: 'MLFLOW_3_16_0', defaultValue: false, description: 'MLflow (3.14.0 / 3.16.0)')
        booleanParam(name: 'NIFI_1_28_1', defaultValue: false, description: 'NiFi 1.28.1')
        booleanParam(name: 'NIFI2_2_7_2', defaultValue: false, description: 'NiFi 2 (2.7.2 / 2.8.0)')
        booleanParam(name: 'REGISTRY_1_0_0', defaultValue: false, description: 'Schema Registry 1.0.0')
        booleanParam(name: 'SEATUNNEL_2_3_13', defaultValue: false, description: 'SeaTunnel 2.3.13')
        booleanParam(name: 'SPARK3_3_5_5', defaultValue: false, description: 'Spark 3 (3.5.5 / 3.5.8)')
        booleanParam(name: 'SPARK4_4_1_1', defaultValue: false, description: 'Spark 4 (4.1.1 / 4.1.2)')
        booleanParam(name: 'SPARK_RAPIDS_26_02_2', defaultValue: false, description: 'Spark Rapids (26.02.2 / 26.08.0)')
        booleanParam(name: 'SPARK_OPERATOR', defaultValue: false, description: 'Spark Operator')
        booleanParam(name: 'TRINO_472', defaultValue: false, description: 'Trino 472')
        booleanParam(name: 'TRINO_481', defaultValue: false, description: 'Trino 481')
        booleanParam(name: 'TRINO_GATEWAY_17', defaultValue: false, description: 'Trino Gateway (17 / 19)')
        booleanParam(name: 'YUNIKORN', defaultValue: false, description: 'YuniKorn (core + k8shim)')
        booleanParam(name: 'POLARIS', defaultValue: false, description: 'Polaris')
        booleanParam(name: 'CLICKHOUSE_25_5_4_38', defaultValue: false, description: 'ClickHouse (25.5.4.38 / 26.3.15.1, CMake/gtest)')

        // --- Test Scope ---
        string(
            name: 'TESTS',
            defaultValue: '',
            description: 'Optional test selector: comp:mod,mod@Class#method (e.g. hive:storage-api,common). Leave empty for catalog default_modules.'
        )

        // --- Target OS Hosts ---
        booleanParam(name: 'RHEL8', defaultValue: false, description: 'Target OS: RHEL 8 / Rocky 8')
        string(name: 'RHEL8_IP', defaultValue: '', description: 'IPv4 address of the RHEL 8 host (required if RHEL8 is checked).')
        booleanParam(name: 'RHEL9', defaultValue: false, description: 'Target OS: RHEL 9 / Rocky 9')
        string(name: 'RHEL9_IP', defaultValue: '', description: 'IPv4 address of the RHEL 9 host (required if RHEL9 is checked).')
        booleanParam(name: 'RHEL10', defaultValue: false, description: 'Target OS: RHEL 10 / Rocky 10')
        string(name: 'RHEL10_IP', defaultValue: '', description: 'IPv4 address of the RHEL 10 host (required if RHEL10 is checked).')
        booleanParam(name: 'UBUNTU20', defaultValue: false, description: 'Target OS: Ubuntu 20.04 LTS')
        string(name: 'UBUNTU20_IP', defaultValue: '', description: 'IPv4 address of the Ubuntu 20.04 host (required if UBUNTU20 is checked).')
        booleanParam(name: 'UBUNTU22', defaultValue: false, description: 'Target OS: Ubuntu 22.04 LTS')
        string(name: 'UBUNTU22_IP', defaultValue: '', description: 'IPv4 address of the Ubuntu 22.04 host (required if UBUNTU22 is checked).')

        // --- SSH Access ---
        text(
            name: 'SSH_PEM',
            defaultValue: '',
            description: 'Paste the private key PEM for the typed IP. Include the BEGIN and END lines. This box is the key field. The key text is not printed, and the temporary file is deleted after the build.'
        )
        string(
            name: 'SSH_USER',
            defaultValue: 'acceldata',
            description: 'SSH user on the typed IP. The PEM in SSH_PEM must be authorized for this user.'
        )
        string(
            name: 'SSH_PORT',
            defaultValue: '22',
            description: 'SSH port on the typed IP.'
        )
    }

    stages {
        stage('Unit tests') {
            agent { label 'dc_pool' }
            steps {
                checkout scm
                script {
                    def componentMap = [
                        HIVE_4_1_0          : ['hive'],
                        PINOT               : ['pinot'],
                        HBASE_2_6           : ['hbase'],
                        AIRFLOW_2_8_3       : ['airflow'],
                        AIRFLOW_3_2_2       : ['airflow'],
                        CELEBORN_0_6_2      : ['celeborn'],
                        CELEBORN_0_6_3      : ['celeborn'],
                        FLINK_1_19_1        : ['flink'],
                        FLINK_2_2_1         : ['flink'],
                        GRAVITINO_1_3_0     : ['gravitino'],
                        JUPYTERHUB_5_2_1    : ['jupyterhub'],
                        JUPYTERHUB_5_5_0    : ['jupyterhub'],
                        RANGER_2_5_0        : ['ranger'],
                        RANGER_2_9_0        : ['ranger'],
                        ZOOKEEPER_3_8_4     : ['zookeeper'],
                        ZOOKEEPER_3_8_6     : ['zookeeper'],
                        HADOOP              : ['hadoop'],
                        TEZ                 : ['tez'],
                        DRUID               : ['druid'],
                        KNOX                : ['knox'],
                        KAFKA               : ['kafka'],
                        KAFKA3_3_7_2        : ['kafka3'],
                        KAFKA3_3_9_2        : ['kafka3'],
                        KAFKA4_4_3_0        : ['kafka4'],
                        MLFLOW_3_16_0       : ['mlflow'],
                        NIFI_1_28_1         : ['nifi'],
                        NIFI2_2_7_2         : ['nifi2'],
                        REGISTRY_1_0_0      : ['registry'],
                        SEATUNNEL_2_3_13    : ['seatunnel'],
                        SPARK3_3_5_5        : ['spark3'],
                        SPARK4_4_1_1        : ['spark4'],
                        SPARK_RAPIDS_26_02_2: ['spark-rapids'],
                        SPARK_OPERATOR      : ['spark-operator'],
                        TRINO_472           : ['trino'],
                        TRINO_481           : ['trino'],
                        TRINO_GATEWAY_17    : ['trino-gateway'],
                        YUNIKORN            : ['yunikorn-core', 'yunikorn-k8shim'],
                        POLARIS             : ['polaris'],
                        CLICKHOUSE_25_5_4_38: ['clickhouse'],
                    ]

                    def chosen = [] as LinkedHashSet
                    componentMap.each { paramName, ids ->
                        if (params[paramName]) {
                            ids.each { chosen.add(it) }
                        }
                    }
                    if (chosen.isEmpty()) {
                        error('Select at least one component checkbox.')
                    }
                    def components = chosen.join(',')

                    def osDefs = [
                        [param: 'RHEL8', ipParam: 'RHEL8_IP', os: 'rhel8', label: 'RHEL 8'],
                        [param: 'RHEL9', ipParam: 'RHEL9_IP', os: 'rhel9', label: 'RHEL 9'],
                        [param: 'RHEL10', ipParam: 'RHEL10_IP', os: 'rhel10', label: 'RHEL 10'],
                        [param: 'UBUNTU20', ipParam: 'UBUNTU20_IP', os: 'ubuntu20', label: 'Ubuntu 20.04'],
                        [param: 'UBUNTU22', ipParam: 'UBUNTU22_IP', os: 'ubuntu22', label: 'Ubuntu 22.04'],
                    ]
                    def selected = []
                        for (def item : osDefs) {
                            def ip = (params[item.ipParam] ?: '').trim()
                            if (!params[item.param]) {
                            echo "${item.label} is not selected."
                            } else if (!ip) {
                            error("${item.label} is selected. Type its IP in ${item.ipParam}.")
                            } else if (!validIpv4(ip)) {
                            error("${item.ipParam} '${ip}' is not an IPv4 address.")
                            } else {
                            selected.add(item + [ip: ip])
                        }
                    }
                    if (!selected) {
                        error('Select at least one OS and type its IP.')
                    }

                    def flavor = params.FLAVOR
                    def release = (params.RELEASE ?: '').trim() ?: '3.3.6.6'
                    def gitBranch = (params.GIT_BRANCH ?: '').trim()
                    def tests = params.TESTS ?: ''
                    def sshUser = (params.SSH_USER ?: 'acceldata').trim()
                    def sshPort = (params.SSH_PORT ?: '22').trim()
                    def sshPem = (params.SSH_PEM ?: '').trim()
                    if (!sshPem) {
                        error('SSH_PEM is empty. Paste the private key PEM for the typed IP.')
                    }
                    def branchFlag = (flavor == 'odp' && gitBranch) ? "--component-branch '${gitBranch}'" : ''

                    def keyFile = "${env.WORKSPACE}/.ssh_key_${env.BUILD_NUMBER}.pem"
                    try {
                        writeFile file: keyFile, text: sshPem + "\n"
                        sh "chmod 600 '${keyFile}'"
                        for (def item : selected) {
                            stage("${item.label} ${flavor}") {
                                withCredentials([string(credentialsId: 'odp-ops-github-token', variable: 'GITHUB_TOKEN')]) {
                                    sh """
set -euo pipefail
set +x
if [ ! -f odp_unit_test/execute_unit_tests.py ]; then
  rm -rf odp_unit_test
  ASKPASS=\$(mktemp)
  trap 'rm -f "\$ASKPASS"' EXIT
  cat > "\$ASKPASS" << 'EOS'
#!/bin/sh
case "\$1" in
  *Username*) printf '%s\\n' "x-access-token" ;;
  *) printf '%s\\n' "\$GITHUB_TOKEN" ;;
esac
EOS
  chmod 700 "\$ASKPASS"
  GIT_ASKPASS="\$ASKPASS" GIT_TERMINAL_PROMPT=0 \\
    git clone --depth 1 -b feature/odp-unit-test-platform https://github.com/acceldata-io/test-utilities.git odp_unit_test
fi
cd odp_unit_test
python3 execute_unit_tests.py \\
  --components '${components}' \\
  --jenkins-id '${env.BUILD_NUMBER}' \\
  --rp-upload false \\
  --release '${release}' \\
  --flavor '${flavor}' \\
  --backend native_ssh \\
  --os '${item.os}' \\
  --native-host '${item.ip}' \\
  --native-user '${sshUser}' \\
  --native-identity '${keyFile}' \\
  --use-docker false \\
  ${branchFlag} \\
  --tests '${tests}'
"""
                                }
                            }
                        }
                        } finally {
                        sh "rm -f '${keyFile}'"
                    }
                }
            }
        }
    }
}
