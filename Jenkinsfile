// Thin Job B: checkout this repo and run the unified orchestrator.
// Does not embed hive-ci.sh as Base64. The legacy remote driver remains at
// scripts/hive-ci.sh until native_ssh is proven on an OS IP.
// Do not POST this file to Jenkins until the user asks to sync.
// SSH uses a Jenkins credential (file), never an SSH_PEM build parameter.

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
        string(name: 'COMPONENTS', defaultValue: 'jupyterhub', description: 'Catalog component ids, comma-separated (hive, pinot, hbase, airflow, celeborn, flink, gravitino, jupyterhub).')
        choice(name: 'FLAVOR', choices: ['upstream', 'odp'], description: 'Catalog flavor.')
        string(name: 'RELEASE', defaultValue: '3.3.6.6', description: 'ODP release line for toolchain defaults. Upstream tags come from the catalog versions block.')
        string(name: 'TESTS', defaultValue: '', description: 'Optional TESTS grammar: comp:mod,mod@Class. Empty uses default_modules.')
        booleanParam(name: 'RHEL8', defaultValue: false, description: 'Run on RHEL 8')
        string(name: 'RHEL8_IP', defaultValue: '', description: 'RHEL 8 IP. Required when RHEL8 is checked.')
        booleanParam(name: 'RHEL9', defaultValue: false, description: 'Run on RHEL 9')
        string(name: 'RHEL9_IP', defaultValue: '', description: 'RHEL 9 IP.')
        booleanParam(name: 'RHEL10', defaultValue: false, description: 'Run on RHEL 10')
        string(name: 'RHEL10_IP', defaultValue: '', description: 'RHEL 10 IP.')
        booleanParam(name: 'UBUNTU20', defaultValue: false, description: 'Run on Ubuntu 20.04')
        string(name: 'UBUNTU20_IP', defaultValue: '', description: 'Ubuntu 20.04 IP.')
        booleanParam(name: 'UBUNTU22', defaultValue: false, description: 'Run on Ubuntu 22.04')
        string(name: 'UBUNTU22_IP', defaultValue: '', description: 'Ubuntu 22.04 IP.')
        string(name: 'SSH_USER', defaultValue: 'acceldata', description: 'SSH user on the typed IP.')
        credentials(name: 'SSH_IDENTITY', credentialType: 'com.cloudbees.jenkins.plugins.sshcredentials.impl.BasicSSHUserPrivateKey', defaultValue: '', required: true, description: 'SSH private key credential. Not a PEM text parameter.')
    }

    stages {
        stage('Unit tests') {
            agent { label 'usdc_runner' }
            steps {
                checkout scm
                script {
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
                    def components = (params.COMPONENTS ?: '').trim()
                    if (!components) {
                        error('COMPONENTS is empty.')
                    }
                    def flavor = params.FLAVOR
                    def release = params.RELEASE
                    def tests = params.TESTS ?: ''
                    def sshUser = (params.SSH_USER ?: 'acceldata').trim()
                    for (def item : selected) {
                        stage("${item.label} ${flavor}") {
                            withCredentials([sshUserPrivateKey(credentialsId: params.SSH_IDENTITY, keyFileVariable: 'NATIVE_KEY')]) {
                                sh """
set -euo pipefail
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
  --native-identity "\$NATIVE_KEY" \\
  --use-docker false \\
  --tests '${tests}'
"""
                            }
                        }
                    }
                }
            }
        }
    }
}
