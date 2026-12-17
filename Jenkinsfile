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
        booleanParam(name: 'AMBARI_3_0_0', defaultValue: false, description: 'Ambari 3.0.0 (release-3.0.0)')
        booleanParam(name: 'CRUISE_CONTROL_2_5_84', defaultValue: false, description: 'Cruise Control 2.5.84')
        booleanParam(name: 'CRUISE_CONTROL_2_5_137', defaultValue: false, description: 'Cruise Control 2.5.137')
        booleanParam(name: 'DRUID_29_0_1', defaultValue: false, description: 'Druid 29.0.1')
        booleanParam(name: 'HADOOP_3_3_6', defaultValue: false, description: 'Hadoop 3.3.6')
        booleanParam(name: 'KNOX_2_0_0', defaultValue: false, description: 'Knox 2.0.0 (v2.0.0 branch)')
        booleanParam(name: 'LIVY_0_8_0', defaultValue: false, description: 'Livy 0.8.0-incubating')
        booleanParam(name: 'OOZIE_5_2_1', defaultValue: false, description: 'Oozie 5.2.1')
        booleanParam(name: 'OZONE_1_4_1', defaultValue: false, description: 'Ozone 1.4.1')
        booleanParam(name: 'PHOENIX_5_2_1', defaultValue: false, description: 'Phoenix 5.2.1')
        booleanParam(name: 'SPARK_2_4_8', defaultValue: false, description: 'Spark 2.4.8')
        booleanParam(name: 'SQOOP_1_4_7', defaultValue: false, description: 'Sqoop 1.4.7-rc0 (closest public tag to ODP 1.4.8)')
        booleanParam(name: 'TEZ_0_10_4', defaultValue: false, description: 'Tez 0.10.4')
        booleanParam(name: 'TRINO_GATEWAY_15', defaultValue: false, description: 'Trino Gateway 15')
        booleanParam(name: 'ZEPPELIN_0_12_0', defaultValue: false, description: 'Zeppelin 0.12.0')
        booleanParam(name: 'TRINO_HADOOP_APACHE_3_3_5_3', defaultValue: false, description: 'Trino Hadoop Apache 3.3.5-3')
        booleanParam(name: 'TRINO_HIVE_APACHE_3_1_2_23', defaultValue: false, description: 'Trino Hive Apache 3.1.2-23 (closest public tag to ODP 3.1.2-24)')
        booleanParam(name: 'TRINO_HIVE_JDBC_0_13_1_10', defaultValue: false, description: 'Trino Hive JDBC 0.13.1-10')
        booleanParam(name: 'POLARIS_1_7_0', defaultValue: false, description: 'Apache Polaris 1.7.0')
        booleanParam(name: 'BIGTOP_3_1_0', defaultValue: false, description: 'Apache Bigtop 3.1.0')
        booleanParam(name: 'SOLR_8_11_3', defaultValue: false, description: 'Lucene/Solr 8.11.3 (lucene-solr monorepo tag)')

        // --- Upstream Main-Branch Components (Wave 1) ---
        booleanParam(name: 'MAIN_CAMEL_KAFKA_CONNECTOR', defaultValue: false, description: 'Apache Camel Kafka Connector (main)')
        booleanParam(name: 'MAIN_DRUID', defaultValue: false, description: 'Apache Druid (master)')
        booleanParam(name: 'MAIN_FLINK', defaultValue: false, description: 'Apache Flink (master)')
        booleanParam(name: 'MAIN_HADOOP', defaultValue: false, description: 'Apache Hadoop (trunk)')
        booleanParam(name: 'MAIN_HBASE', defaultValue: false, description: 'Apache HBase (master)')
        booleanParam(name: 'MAIN_HBASE_CONNECTORS', defaultValue: false, description: 'Apache HBase Connectors (master)')
        booleanParam(name: 'MAIN_HIVE', defaultValue: false, description: 'Apache Hive (master)')
        booleanParam(name: 'MAIN_HUDI', defaultValue: false, description: 'Apache Hudi (master)')
        booleanParam(name: 'MAIN_KAFKA_CONNECT_HDFS', defaultValue: false, description: 'Kafka Connect HDFS (master)')

        // --- Upstream Main-Branch Components (Wave 2) ---
        booleanParam(name: 'MAIN_NIFI', defaultValue: false, description: 'Apache NiFi (main)')
        booleanParam(name: 'MAIN_AMBARI', defaultValue: false, description: 'Apache Ambari (trunk)')
        booleanParam(name: 'MAIN_AMBARI_INFRA', defaultValue: false, description: 'Apache Ambari Infra (master)')
        booleanParam(name: 'MAIN_KINESIS_KAFKA_CONNECTOR', defaultValue: false, description: 'Kinesis Kafka Connector (master)')
        booleanParam(name: 'MAIN_KNOX', defaultValue: false, description: 'Apache Knox (master)')
        booleanParam(name: 'MAIN_LIVY', defaultValue: false, description: 'Apache Livy (master)')
        booleanParam(name: 'MAIN_BIGTOP', defaultValue: false, description: 'Apache Bigtop (master)')
        booleanParam(name: 'MAIN_OOZIE', defaultValue: false, description: 'Apache Oozie (master)')
        booleanParam(name: 'MAIN_OZONE', defaultValue: false, description: 'Apache Ozone (master)')
        booleanParam(name: 'MAIN_PHOENIX', defaultValue: false, description: 'Apache Phoenix (master)')
        booleanParam(name: 'MAIN_PINOT', defaultValue: false, description: 'Apache Pinot (master)')
        booleanParam(name: 'MAIN_RANGER', defaultValue: false, description: 'Apache Ranger (master)')

        // --- Upstream Main-Branch Components (Wave 3/4) ---
        booleanParam(name: 'MAIN_SPARK', defaultValue: false, description: 'Apache Spark (master)')
        booleanParam(name: 'MAIN_SPARK_RAPIDS', defaultValue: false, description: 'NVIDIA Spark RAPIDS (main)')
        booleanParam(name: 'MAIN_TEZ', defaultValue: false, description: 'Apache Tez (master)')
        booleanParam(name: 'MAIN_TRINO', defaultValue: false, description: 'Trino (master)')
        booleanParam(name: 'MAIN_TRINO_HADOOP_APACHE', defaultValue: false, description: 'Trino Hadoop Apache (master)')
        booleanParam(name: 'MAIN_TRINO_HIVE_APACHE', defaultValue: false, description: 'Trino Hive Apache (master)')
        booleanParam(name: 'MAIN_TRINO_HIVE_JDBC', defaultValue: false, description: 'Trino Hive JDBC (master)')
        booleanParam(name: 'MAIN_ZEPPELIN', defaultValue: false, description: 'Apache Zeppelin (master)')
        booleanParam(name: 'MAIN_ZOOKEEPER', defaultValue: false, description: 'Apache ZooKeeper (master)')

        // --- Upstream Main-Branch Components (Gradle group) ---
        booleanParam(name: 'MAIN_KAFKA', defaultValue: false, description: 'Apache Kafka (trunk)')
        booleanParam(name: 'MAIN_KAFKA3', defaultValue: false, description: 'Apache Kafka 3.9 (3.9 branch)')
        booleanParam(name: 'MAIN_CRUISE_CONTROL', defaultValue: false, description: 'LinkedIn Cruise Control (main)')
        booleanParam(name: 'MAIN_CRUISE_CONTROL3', defaultValue: false, description: 'LinkedIn Cruise Control 3.x (release-3.1.x)')
        booleanParam(name: 'MAIN_SOLR', defaultValue: false, description: 'Apache Solr (main)')
        booleanParam(name: 'MAIN_SQOOP', defaultValue: false, description: 'Apache Sqoop (trunk)')
        booleanParam(name: 'MAIN_SPARK3', defaultValue: false, description: 'Apache Spark 3.5 branch (branch-3.5)')
        booleanParam(name: 'MAIN_AIRFLOW', defaultValue: false, description: 'Apache Airflow (main, Python 3.12)')
        booleanParam(name: 'ALL_MODULES', defaultValue: false, description: 'Run every module/test task of each selected component instead of the default module subset. Airflow runs the full unit suite; HBase uses runAllTests. Slow: large repos can exceed the 48h pipeline timeout.')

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
                    // hive-ci.sh is the driver that SSHs to the typed IP and runs the tests.
                    // test-utilities --backend native_ssh still refuses live SSH.
                    def hiveProjects = [
                        HIVE_4_1_0: [
                            upstream: [id: 'hive-upstream', label: 'Apache Hive 4.1.0', url: 'https://github.com/apache/hive.git', ref: 'rel/release-4.1.0', java: '17', maven: '3.9.16'],
                            odp: [id: 'odp-upstream-hive', label: 'Acceldata ODP Hive', url: 'https://github.com/acceldata-io/hive.git', ref: 'ODP-main', java: '17', maven: '3.9.16'],
                        ],
                        PINOT: [
                            upstream: [id: 'pinot-upstream', label: 'Apache Pinot 1.4.0', url: 'https://github.com/apache/pinot.git', ref: 'release-1.4.0', java: '11', maven: '3.9.9'],
                            odp: [id: 'pinot-odp', label: 'Acceldata ODP Pinot', url: 'https://github.com/acceldata-io/pinot.git', ref: 'ODP-main', java: '17', maven: '3.9.12'],
                        ],
                        HBASE_2_6: [
                            upstream: [id: 'hbase-upstream', label: 'Apache HBase 2.6.2', url: 'https://github.com/apache/hbase.git', ref: 'rel/2.6.2', java: '8', maven: '3.9.6'],
                            odp: [id: 'hbase-odp', label: 'Acceldata ODP HBase', url: 'https://github.com/acceldata-io/hbase.git', ref: 'ODP-main', java: '8', maven: '3.9.6'],
                        ],
                        AIRFLOW_2_8_3: [
                            upstream: [id: 'airflow-upstream-2-8-3', label: 'Apache Airflow 2.8.3', url: 'https://github.com/apache/airflow.git', ref: '2.8.3', java: '', maven: ''],
                            odp: [id: 'airflow-odp-2-8-3', label: 'Acceldata ODP Airflow 2.8.3', url: 'https://github.com/acceldata-io/airflow.git', ref: 'ODP-main', java: '', maven: ''],
                        ],
                        AIRFLOW_3_2_2: [
                            upstream: [id: 'airflow-upstream-3-2-2', label: 'Apache Airflow 3.2.2', url: 'https://github.com/apache/airflow.git', ref: '3.2.2', java: '', maven: ''],
                            odp: [id: 'airflow-odp-3-2-2', label: 'Acceldata ODP Airflow 3.2.2', url: 'https://github.com/acceldata-io/airflow.git', ref: 'ODP-main-3.2.2', java: '', maven: ''],
                        ],
                        CELEBORN_0_6_2: [upstream: [id: 'celeborn-upstream-0-6-2', label: 'Apache Celeborn 0.6.2', url: 'https://github.com/apache/celeborn.git', ref: 'v0.6.2', java: '8', maven: '3.9.9']],
                        CELEBORN_0_6_3: [upstream: [id: 'celeborn-upstream-0-6-3', label: 'Apache Celeborn 0.6.3', url: 'https://github.com/apache/celeborn.git', ref: 'v0.6.3', java: '8', maven: '3.9.9']],
                        FLINK_1_19_1: [upstream: [id: 'flink-upstream-1-19-1', label: 'Apache Flink 1.19.1', url: 'https://github.com/apache/flink.git', ref: 'release-1.19.1', java: '8', maven: '3.8.6']],
                        FLINK_2_2_1: [upstream: [id: 'flink-upstream-2-2-1', label: 'Apache Flink 2.2.1', url: 'https://github.com/apache/flink.git', ref: 'release-2.2.1', java: '17', maven: '3.8.6']],
                        GRAVITINO_1_3_0: [upstream: [id: 'gravitino-upstream-1-3-0', label: 'Apache Gravitino 1.3.0', url: 'https://github.com/apache/gravitino.git', ref: 'v1.3.0', java: '17', maven: '']],
                        JUPYTERHUB_5_2_1: [upstream: [id: 'jupyterhub-upstream-5-2-1', label: 'JupyterHub 5.2.1', url: 'https://github.com/jupyterhub/jupyterhub.git', ref: '5.2.1', java: '', maven: '']],
                        JUPYTERHUB_5_5_0: [upstream: [id: 'jupyterhub-upstream-5-5-0', label: 'JupyterHub 5.5.0', url: 'https://github.com/jupyterhub/jupyterhub.git', ref: '5.5.0', java: '', maven: '']],
                        ZOOKEEPER_3_8_4: [upstream: [id: 'zookeeper-upstream-3-8-4', label: 'Apache ZooKeeper 3.8.4', url: 'https://github.com/apache/zookeeper.git', ref: 'release-3.8.4', java: '8', maven: '3.9.9']],
                        ZOOKEEPER_3_8_6: [upstream: [id: 'zookeeper-upstream-3-8-6', label: 'Apache ZooKeeper 3.8.6', url: 'https://github.com/apache/zookeeper.git', ref: 'release-3.8.6', java: '8', maven: '3.9.9']],
                        KAFKA: [upstream: [id: 'kafka-upstream-2-8-2', label: 'Apache Kafka 2.8.2', url: 'https://github.com/apache/kafka.git', ref: '2.8.2', java: '11', maven: '']],
                        CLICKHOUSE_25_5_4_38: [upstream: [id: 'clickhouse-upstream-25-5-4-38', label: 'ClickHouse 25.5.4.38', url: 'https://github.com/ClickHouse/ClickHouse.git', ref: 'v25.5.4.38-stable', java: '', maven: '']],
                        NIFI_1_28_1: [upstream: [id: 'nifi-upstream-1-28-1', label: 'Apache NiFi 1.28.1', url: 'https://github.com/apache/nifi.git', ref: 'rel/nifi-1.28.1', java: '17', maven: '3.9.9']],
                        NIFI2_2_7_2: [upstream: [id: 'nifi-upstream-2-7-2', label: 'Apache NiFi 2.7.2', url: 'https://github.com/apache/nifi.git', ref: 'rel/nifi-2.7.2', java: '21', maven: '3.9.11']],
                        RANGER_2_5_0: [upstream: [id: 'ranger-upstream-2-5-0', label: 'Apache Ranger 2.5.0', url: 'https://github.com/apache/ranger.git', ref: 'release-ranger-2.5.0', java: '11', maven: '3.9.12']],
                        RANGER_2_9_0: [upstream: [id: 'ranger-upstream-2-9-0', label: 'Apache Ranger 2.9.0', url: 'https://github.com/apache/ranger.git', ref: 'release-ranger-2.9.0', java: '11', maven: '3.9.12']],
                        REGISTRY_1_0_0: [upstream: [id: 'registry-upstream-1-0-0-rc2', label: 'Schema Registry 1.0.0-rc2 (upstream RC, no final tag)', url: 'https://github.com/hortonworks/registry.git', ref: '1.0.0-rc2', java: '8', maven: '']],
                        SEATUNNEL_2_3_13: [upstream: [id: 'seatunnel-upstream-2-3-13', label: 'Apache SeaTunnel 2.3.13', url: 'https://github.com/apache/seatunnel.git', ref: '2.3.13', java: '8', maven: '3.9.9']],
                        SPARK3_3_5_5: [upstream: [id: 'spark-upstream-3-5-5', label: 'Apache Spark 3.5.5', url: 'https://github.com/apache/spark.git', ref: 'v3.5.5', java: '8', maven: '3.9.6']],
                        SPARK4_4_1_1: [upstream: [id: 'spark-upstream-4-1-1', label: 'Apache Spark 4.1.1', url: 'https://github.com/apache/spark.git', ref: 'v4.1.1', java: '17', maven: '3.9.11']],
                        SPARK_RAPIDS_26_02_2: [upstream: [id: 'spark-rapids-upstream-26-02-2', label: 'Spark RAPIDS 26.02.2', url: 'https://github.com/NVIDIA/spark-rapids.git', ref: 'v26.02.2', java: '8', maven: '3.9.9']],
                        TRINO_472: [upstream: [id: 'trino-upstream-472', label: 'Trino 472', url: 'https://github.com/trinodb/trino.git', ref: '472', java: '23', maven: '3.9.12']],
                        TRINO_481: [upstream: [id: 'trino-upstream-481', label: 'Trino 481', url: 'https://github.com/trinodb/trino.git', ref: '481', java: '25', maven: '3.9.12']],
                        TRINO_GATEWAY_17: [upstream: [id: 'trino-gateway-upstream-17', label: 'Trino Gateway 17', url: 'https://github.com/trinodb/trino-gateway.git', ref: '17', java: '25', maven: '3.9.12']],
                        YUNIKORN: [upstream: [id: 'yunikorn-upstream-1-10-0', label: 'Apache YuniKorn 1.10.0', url: 'https://github.com/apache/yunikorn-core.git', ref: 'v1.10.0', java: '', maven: '']],
                        AMBARI_3_0_0: [upstream: [id: 'ambari-upstream-3-0-0', label: 'Apache Ambari 3.0.0', url: 'https://github.com/apache/ambari.git', ref: 'release-3.0.0', java: '17', maven: '3.9.9']],
                        CRUISE_CONTROL_2_5_84: [upstream: [id: 'cruise-control-upstream-2-5-84', label: 'LinkedIn Cruise Control 2.5.84', url: 'https://github.com/linkedin/cruise-control.git', ref: '2.5.84', java: '11', maven: '']],
                        CRUISE_CONTROL_2_5_137: [upstream: [id: 'cruise-control-upstream-2-5-137', label: 'LinkedIn Cruise Control 2.5.137', url: 'https://github.com/linkedin/cruise-control.git', ref: '2.5.137', java: '11', maven: '']],
                        DRUID_29_0_1: [upstream: [id: 'druid-upstream-29-0-1', label: 'Apache Druid 29.0.1', url: 'https://github.com/apache/druid.git', ref: 'druid-29.0.1', java: '17', maven: '3.9.12']],
                        HADOOP_3_3_6: [upstream: [id: 'hadoop-upstream-3-3-6', label: 'Apache Hadoop 3.3.6', url: 'https://github.com/apache/hadoop.git', ref: 'rel/release-3.3.6', java: '8', maven: '3.9.9']],
                        KAFKA3_3_7_2: [upstream: [id: 'kafka-upstream-3-7-2', label: 'Apache Kafka 3.7.2', url: 'https://github.com/apache/kafka.git', ref: '3.7.2', java: '11', maven: '']],
                        KAFKA4_4_3_0: [upstream: [id: 'kafka-upstream-4-3-0', label: 'Apache Kafka 4.3.0', url: 'https://github.com/apache/kafka.git', ref: '4.3.0', java: '17', maven: '']],
                        KNOX_2_0_0: [upstream: [id: 'knox-upstream-2-0-0', label: 'Apache Knox 2.0.0', url: 'https://github.com/apache/knox.git', ref: 'v2.0.0', java: '8', maven: '3.9.9']],
                        LIVY_0_8_0: [upstream: [id: 'livy-upstream-0-8-0', label: 'Apache Livy 0.8.0', url: 'https://github.com/apache/incubator-livy.git', ref: 'v0.8.0-incubating', java: '8', maven: '3.9.9']],
                        OOZIE_5_2_1: [upstream: [id: 'oozie-upstream-5-2-1', label: 'Apache Oozie 5.2.1', url: 'https://github.com/apache/oozie.git', ref: 'release-5.2.1', java: '8', maven: '3.9.9']],
                        OZONE_1_4_1: [upstream: [id: 'ozone-upstream-1-4-1', label: 'Apache Ozone 1.4.1', url: 'https://github.com/apache/ozone.git', ref: 'ozone-1.4.1', java: '8', maven: '3.9.9']],
                        PHOENIX_5_2_1: [upstream: [id: 'phoenix-upstream-5-2-1', label: 'Apache Phoenix 5.2.1', url: 'https://github.com/apache/phoenix.git', ref: '5.2.1', java: '8', maven: '3.9.9']],
                        SPARK_2_4_8: [upstream: [id: 'spark-upstream-2-4-8', label: 'Apache Spark 2.4.8', url: 'https://github.com/apache/spark.git', ref: 'v2.4.8', java: '8', maven: '3.9.6']],
                        SQOOP_1_4_7: [upstream: [id: 'sqoop-upstream-1-4-7', label: 'Apache Sqoop 1.4.7-rc0 (closest to ODP 1.4.8)', url: 'https://github.com/apache/sqoop.git', ref: 'release-1.4.7-rc0', java: '8', maven: '']],
                        TEZ_0_10_4: [upstream: [id: 'tez-upstream-0-10-4', label: 'Apache Tez 0.10.4', url: 'https://github.com/apache/tez.git', ref: 'rel/release-0.10.4', java: '8', maven: '3.9.9']],
                        TRINO_GATEWAY_15: [upstream: [id: 'trino-gateway-upstream-15', label: 'Trino Gateway 15', url: 'https://github.com/trinodb/trino-gateway.git', ref: '15', java: '21', maven: '3.9.12']],
                        ZEPPELIN_0_12_0: [upstream: [id: 'zeppelin-upstream-0-12-0', label: 'Apache Zeppelin 0.12.0', url: 'https://github.com/apache/zeppelin.git', ref: 'v0.12.0', java: '11', maven: '3.9.9']],
                                                TRINO_HADOOP_APACHE_3_3_5_3: [upstream: [id: 'trino-hadoop-apache-upstream-3-3-5-3', label: 'Trino Hadoop Apache 3.3.5-3', url: 'https://github.com/trinodb/trino-hadoop-apache.git', ref: '3.3.5-3', java: '8', maven: '3.9.12']],
                        TRINO_HIVE_APACHE_3_1_2_23: [upstream: [id: 'trino-hive-apache-upstream-3-1-2-23', label: 'Trino Hive Apache 3.1.2-23', url: 'https://github.com/trinodb/trino-hive-apache.git', ref: '3.1.2-23', java: '8', maven: '3.9.12']],
                        TRINO_HIVE_JDBC_0_13_1_10: [upstream: [id: 'trino-hive-jdbc-upstream-0-13-1-10', label: 'Trino Hive JDBC 0.13.1-10', url: 'https://github.com/trinodb/trino-hive-jdbc.git', ref: '0.13.1-10', java: '8', maven: '3.9.12']],
                        POLARIS_1_7_0: [upstream: [id: 'polaris-upstream-1-7-0', label: 'Apache Polaris 1.7.0', url: 'https://github.com/apache/polaris.git', ref: 'apache-polaris-1.7.0', java: '21', maven: '3.9.12']],
                        BIGTOP_3_1_0: [upstream: [id: 'bigtop-upstream-3-1-0', label: 'Apache Bigtop 3.1.0', url: 'https://github.com/apache/bigtop.git', ref: 'release-3.1.0', java: '8', maven: '3.9.9']],
                        SOLR_8_11_3: [upstream: [id: 'solr-upstream-8-11-3', label: 'Apache Lucene-Solr 8.11.3', url: 'https://github.com/apache/lucene-solr.git', ref: 'releases/lucene-solr/8.11.3', java: '11', maven: '']],
                                                MAIN_CAMEL_KAFKA_CONNECTOR: [upstream: [id: 'main-camel-kafka-connector', label: 'Apache Camel Kafka Connector (main)', url: 'https://github.com/apache/camel-kafka-connector.git', ref: 'main', java: '17', maven: '3.9.12']],
                        MAIN_DRUID: [upstream: [id: 'main-druid', label: 'Apache Druid (master)', url: 'https://github.com/apache/druid.git', ref: 'master', java: '25', maven: '3.9.12']],
                        MAIN_FLINK: [upstream: [id: 'main-flink', label: 'Apache Flink (master)', url: 'https://github.com/apache/flink.git', ref: 'master', java: '17', maven: '3.9.16']],
                        MAIN_HADOOP: [upstream: [id: 'main-hadoop', label: 'Apache Hadoop (trunk)', url: 'https://github.com/apache/hadoop.git', ref: 'trunk', java: '17', maven: '3.9.12']],
                        MAIN_HBASE: [upstream: [id: 'main-hbase', label: 'Apache HBase (master)', url: 'https://github.com/apache/hbase.git', ref: 'master', java: '17', maven: '3.9.12']],
                        MAIN_HBASE_CONNECTORS: [upstream: [id: 'main-hbase-connectors', label: 'Apache HBase Connectors (master)', url: 'https://github.com/apache/hbase-connectors.git', ref: 'master', java: '8', maven: '3.9.12']],
                        MAIN_HIVE: [upstream: [id: 'main-hive', label: 'Apache Hive (master)', url: 'https://github.com/apache/hive.git', ref: 'master', java: '21', maven: '3.9.16']],
                        MAIN_HUDI: [upstream: [id: 'main-hudi', label: 'Apache Hudi (master)', url: 'https://github.com/apache/hudi.git', ref: 'master', java: '11', maven: '3.9.12']],
                        MAIN_KAFKA_CONNECT_HDFS: [upstream: [id: 'main-kafka-connect-hdfs', label: 'Kafka Connect HDFS (master)', url: 'https://github.com/confluentinc/kafka-connect-hdfs.git', ref: 'master', java: '11', maven: '3.9.12']],
                        MAIN_NIFI: [upstream: [id: 'main-nifi', label: 'Apache NiFi (main)', url: 'https://github.com/apache/nifi.git', ref: 'main', java: '21', maven: '3.9.11']],
                        MAIN_AMBARI: [upstream: [id: 'main-ambari', label: 'Apache Ambari (trunk)', url: 'https://github.com/apache/ambari.git', ref: 'trunk', java: '17', maven: '3.9.9']],
                        MAIN_AMBARI_INFRA: [upstream: [id: 'main-ambari-infra', label: 'Apache Ambari Infra (master)', url: 'https://github.com/apache/ambari-infra.git', ref: 'master', java: '8', maven: '3.9.9']],
                        MAIN_KINESIS_KAFKA_CONNECTOR: [upstream: [id: 'main-kinesis-kafka-connector', label: 'Kinesis Kafka Connector (master)', url: 'https://github.com/awslabs/kinesis-kafka-connector.git', ref: 'master', java: '11', maven: '3.9.12']],
                        MAIN_KNOX: [upstream: [id: 'main-knox', label: 'Apache Knox (master)', url: 'https://github.com/apache/knox.git', ref: 'master', java: '17', maven: '3.9.12']],
                        MAIN_LIVY: [upstream: [id: 'main-livy', label: 'Apache Livy (master)', url: 'https://github.com/apache/incubator-livy.git', ref: 'master', java: '17', maven: '3.9.12']],
                        MAIN_BIGTOP: [upstream: [id: 'main-bigtop', label: 'Apache Bigtop (master)', url: 'https://github.com/apache/bigtop.git', ref: 'master', java: '8', maven: '3.9.12']],
                        MAIN_OOZIE: [upstream: [id: 'main-oozie', label: 'Apache Oozie (master)', url: 'https://github.com/apache/oozie.git', ref: 'master', java: '8', maven: '3.9.12']],
                        MAIN_OZONE: [upstream: [id: 'main-ozone', label: 'Apache Ozone (master)', url: 'https://github.com/apache/ozone.git', ref: 'master', java: '17', maven: '3.9.12']],
                        MAIN_PHOENIX: [upstream: [id: 'main-phoenix', label: 'Apache Phoenix (master)', url: 'https://github.com/apache/phoenix.git', ref: 'master', java: '8', maven: '3.9.12']],
                        MAIN_PINOT: [upstream: [id: 'main-pinot', label: 'Apache Pinot (master)', url: 'https://github.com/apache/pinot.git', ref: 'master', java: '25', maven: '3.9.12']],
                        MAIN_RANGER: [upstream: [id: 'main-ranger', label: 'Apache Ranger (master)', url: 'https://github.com/apache/ranger.git', ref: 'master', java: '17', maven: '3.9.12']],
                        MAIN_SPARK: [upstream: [id: 'main-spark', label: 'Apache Spark (master)', url: 'https://github.com/apache/spark.git', ref: 'master', java: '21', maven: '3.10.1']],
                        MAIN_SPARK_RAPIDS: [upstream: [id: 'main-spark-rapids', label: 'NVIDIA Spark RAPIDS (main)', url: 'https://github.com/NVIDIA/spark-rapids.git', ref: 'main', java: '17', maven: '3.9.12']],
                        MAIN_TEZ: [upstream: [id: 'main-tez', label: 'Apache Tez (master)', url: 'https://github.com/apache/tez.git', ref: 'master', java: '21', maven: '3.9.12']],
                        MAIN_TRINO: [upstream: [id: 'main-trino', label: 'Trino (master)', url: 'https://github.com/trinodb/trino.git', ref: 'master', java: '25', maven: '3.9.12']],
                        MAIN_TRINO_HADOOP_APACHE: [upstream: [id: 'main-trino-hadoop-apache', label: 'Trino Hadoop Apache (master)', url: 'https://github.com/trinodb/trino-hadoop-apache.git', ref: 'master', java: '21', maven: '3.9.12']],
                        MAIN_TRINO_HIVE_APACHE: [upstream: [id: 'main-trino-hive-apache', label: 'Trino Hive Apache (master)', url: 'https://github.com/trinodb/trino-hive-apache.git', ref: 'master', java: '8', maven: '3.9.12']],
                        MAIN_TRINO_HIVE_JDBC: [upstream: [id: 'main-trino-hive-jdbc', label: 'Trino Hive JDBC (master)', url: 'https://github.com/trinodb/trino-hive-jdbc.git', ref: 'master', java: '21', maven: '3.9.12']],
                        MAIN_ZEPPELIN: [upstream: [id: 'main-zeppelin', label: 'Apache Zeppelin (master)', url: 'https://github.com/apache/zeppelin.git', ref: 'master', java: '11', maven: '3.9.12']],
                        MAIN_ZOOKEEPER: [upstream: [id: 'main-zookeeper', label: 'Apache ZooKeeper (master)', url: 'https://github.com/apache/zookeeper.git', ref: 'master', java: '17', maven: '3.9.12']],
                        MAIN_KAFKA: [upstream: [id: 'main-kafka', label: 'Apache Kafka (trunk)', url: 'https://github.com/apache/kafka.git', ref: 'trunk', java: '17', maven: '']],
                        MAIN_KAFKA3: [upstream: [id: 'main-kafka3', label: 'Apache Kafka 3.9 (3.9 branch)', url: 'https://github.com/apache/kafka.git', ref: '3.9', java: '17', maven: '']],
                        MAIN_CRUISE_CONTROL: [upstream: [id: 'main-cruise-control', label: 'LinkedIn Cruise Control (main)', url: 'https://github.com/linkedin/cruise-control.git', ref: 'main', java: '17', maven: '']],
                        MAIN_CRUISE_CONTROL3: [upstream: [id: 'main-cruise-control3', label: 'LinkedIn Cruise Control 3.x (release-3.1.x)', url: 'https://github.com/linkedin/cruise-control.git', ref: 'release-3.1.x', java: '17', maven: '']],
                        MAIN_SOLR: [upstream: [id: 'main-solr', label: 'Apache Solr (main)', url: 'https://github.com/apache/solr.git', ref: 'main', java: '21', maven: '']],
                        MAIN_SQOOP: [upstream: [id: 'main-sqoop', label: 'Apache Sqoop (trunk)', url: 'https://github.com/apache/sqoop.git', ref: 'trunk', java: '11', maven: '']],
                        MAIN_SPARK3: [upstream: [id: 'main-spark3', label: 'Apache Spark 3.5 branch (branch-3.5)', url: 'https://github.com/apache/spark.git', ref: 'branch-3.5', java: '17', maven: '3.9.9']],
                        MAIN_AIRFLOW: [upstream: [id: 'airflow-upstream-main', label: 'Apache Airflow (main)', url: 'https://github.com/apache/airflow.git', ref: 'main', java: '', maven: '']],
                    ]

                    def flavor = params.FLAVOR
                    def chosen = []
                    def unsupported = []
                    params.keySet().each { paramName ->
                        if (!(params[paramName] instanceof Boolean) || !params[paramName]) {
                            return
                        }
                        // OS targets and run options — not components
                        if (['RHEL8', 'RHEL9', 'RHEL10', 'UBUNTU20', 'UBUNTU22', 'ALL_MODULES'].contains(paramName)) {
                            return
                        }
                        def entry = hiveProjects[paramName]
                        if (!entry) {
                            unsupported.add(paramName)
                            return
                        }
                        def spec = entry[flavor] ?: entry.upstream ?: entry.odp
                        if (!spec) {
                            unsupported.add(paramName)
                            return
                        }
                        chosen.add(spec)
                    }
                    if (!chosen && unsupported) {
                        error("No hive-ci driver for: ${unsupported.join(', ')}")
                    }
                    if (!chosen) {
                        error('Select at least one component checkbox.')
                    }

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

                    def release = (params.RELEASE ?: '').trim() ?: '3.3.6.6'
                    def gitBranch = (params.GIT_BRANCH ?: '').trim()
                    def tests = params.TESTS ?: ''
                    def sshUser = (params.SSH_USER ?: 'acceldata').trim()
                    def sshPort = (params.SSH_PORT ?: '22').trim()
                    def sshPem = (params.SSH_PEM ?: '').trim()
                    if (!sshPem) {
                        error('SSH_PEM is empty. Paste the private key PEM for the typed IP.')
                    }
                    if (flavor == 'odp' && gitBranch) {
                        chosen.each { spec ->
                            if (spec.id.startsWith('odp-') || spec.id.startsWith('pinot-odp') || spec.id.startsWith('hbase-odp') || spec.id.startsWith('airflow-odp')) {
                                spec.ref = gitBranch
                            }
                        }
                    }

                    def keyFile = "${env.WORKSPACE}/.ssh_key_${env.BUILD_NUMBER}.pem"
                    try {
                        // The workspace is reused between builds on the same agent. Old result
                        // folders would otherwise be packed into this Allure report as if they
                        // belonged to this build.
                        sh 'rm -rf results allure-results'
                        writeFile file: keyFile, text: sshPem + "\n"
                        sh "chmod 600 '${keyFile}'"
                        def failed = []
                        for (def item : selected) {
                            for (def spec : chosen) {
                                def label = "${spec.label} on ${item.label}"
                                def stateDir = "${env.WORKSPACE}/run/${spec.id}-${item.os}"
                                def resultsDir = "${env.WORKSPACE}/results/${spec.id}-${item.os}"
                                stage(label) {
                                    def rc = sh(script: """
set -euo pipefail
export SSH_KEY='${keyFile}'
export PROJECT='${spec.id}'
export OS='${item.os}'
export CLUSTER_IP='${item.ip}'
export SSH_USER='${sshUser}'
export SSH_PORT='${sshPort}'
export REQUIRED_JAVA_MAJOR='${spec.java}'
export REQUIRED_MAVEN_VERSION='${spec.maven}'
export AIRFLOW_TEST_PATHS='${tests}'
export COMPONENT_TEST_MODULES='${tests}'
export ALL_MODULES='${params.ALL_MODULES ? 'true' : 'false'}'
export REPO_URL='${spec.url}'
export REPO_REF='${spec.ref}'
export PROJECT_LABEL='${spec.label}'
export OS_LABEL='${item.label}'
export STATE_DIR='${stateDir}'
export LOCAL_RESULTS='${resultsDir}'
export BUILD_TAG='${env.BUILD_TAG}'
driver='${env.WORKSPACE}/scripts/hive-ci.sh'
cleanup() { bash "\$driver" cleanup || true; }
trap cleanup EXIT
bash "\$driver" connect
bash "\$driver" check-os
bash "\$driver" bootstrap-tools
bash "\$driver" verify-tools
bash "\$driver" checkout
set +e
bash "\$driver" build
build_rc=\$?
set -e
bash "\$driver" pack || true
cat > "\$LOCAL_RESULTS/combo.properties" << EOF
project_id=\$PROJECT
project_label=\$PROJECT_LABEL
os_id=\$OS
os_label=\$OS_LABEL
cluster_ip=\$CLUSTER_IP
repo_url=\$REPO_URL
repo_ref=\$REPO_REF
EOF
exit "\$build_rc"
""", returnStatus: true)
                                    if (rc != 0) {
                                        failed.add("${label} (exit ${rc})")
                                                        catchError(buildResult: 'FAILURE', stageResult: 'FAILURE') {
                                            error("${label} failed with exit ${rc}. Reports are under results/${spec.id}-${item.os}.")
                                        }
                                    }
                                }
                            }
                        }
                        if (unsupported) {
                            error("These checkboxes have no hive-ci driver yet: ${unsupported.join(', ')}")
                        }
                        if (failed) {
                            error("Unit tests failed: ${failed.join('; ')}")
                        }
                    } finally {
                        sh "rm -f '${keyFile}'"
                    }
                }
            }
            post {
                always {
                    sh '''
set +e
rm -f run/*/ssh-key run/*/known_hosts run/*/job.env
mkdir -p allure-results
py=python3
for c in python3.12 python3.11 python3.9 python3.8 python3; do
  if command -v "$c" >/dev/null 2>&1; then
    py=$c
    break
  fi
done
for d in results/*; do
  [ -d "$d" ] || continue
  "$py" scripts/allure_from_surefire.py "$d" allure-results || true
done
'''
                    junit testResults: 'results/**/TEST-*.xml', allowEmptyResults: true
                    archiveArtifacts artifacts: 'results/**,allure-results/**', allowEmptyArchive: true
                    script {
                        def published = sh(script: 'find allure-results -type f -name "*-result.json" 2>/dev/null | grep -q .', returnStatus: true) == 0
                        if (published) {
                            try {
                                allure([
                                    includeProperties: false,
                                    jdk: '',
                                    properties: [],
                                    reportBuildPolicy: 'ALWAYS',
                                    results: [[path: 'allure-results']]
                                ])
                                echo "Allure report: ${env.BUILD_URL}allure/"
                            } catch (err) {
                                echo "Allure publisher failed: ${err}"
                            }
                        } else {
                            echo 'No test XML was collected, so there is no Allure report.'
                        }
                    }
                }
            }
        }
    }
}
