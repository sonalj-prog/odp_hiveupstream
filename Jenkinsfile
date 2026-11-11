
pipeline {
    agent none

    options {
        timestamps()
        timeout(time: 8, unit: 'HOURS')
        disableConcurrentBuilds()
        skipDefaultCheckout()
    }

    parameters {
        booleanParam(
            name: 'ODP_UPSTREAM_HIVE',
            defaultValue: false,
            description: 'Run Acceldata ODP Hive tests'
        )

        booleanParam(
            name: 'HIVE_UPSTREAM',
            defaultValue: false,
            description: 'Run Apache Hive 4.1.0 upstream tests'
        )

        booleanParam(name: 'RHEL8', defaultValue: true, description: 'RHEL 8')
        booleanParam(name: 'RHEL9', defaultValue: true, description: 'RHEL 9')
        booleanParam(name: 'RHEL10', defaultValue: true, description: 'RHEL 10')
        booleanParam(name: 'UBUNTU20', defaultValue: true, description: 'Ubuntu 20.04')
        booleanParam(name: 'UBUNTU22', defaultValue: true, description: 'Ubuntu 22.04')
    }

    stages {

        stage('Validate Selection') {
            agent any

            steps {
                script {
                    if (!params.ODP_UPSTREAM_HIVE &&
                        !params.HIVE_UPSTREAM) {
                        error('Please select at least one Hive project.')
                    }

                    if (!(params.RHEL8 || params.RHEL9 ||
                          params.RHEL10 || params.UBUNTU20 ||
                          params.UBUNTU22)) {
                        error('Please select at least one operating system.')
                    }

                    echo 'Project and OS selections validated.'
                }
            }
        }

        stage('Hive Multi-OS Test Matrix') {

            matrix {

                axes {
                    axis {
                        name 'PROJECT'
                        values 'odp-upstream-hive', 'hive-upstream'
                    }

                    axis {
                        name 'OS'
                        values 'rhel8', 'rhel9', 'rhel10',
                               'ubuntu20', 'ubuntu22'
                    }
                }

                when {
                    beforeAgent true

                    expression {
                        def projectSelected =
                            (env.PROJECT == 'odp-upstream-hive' &&
                             params.ODP_UPSTREAM_HIVE) ||
                            (env.PROJECT == 'hive-upstream' &&
                             params.HIVE_UPSTREAM)

                        def osSelected = false

                        switch (env.OS) {
                            case 'rhel8':
                                osSelected = params.RHEL8
                                break
                            case 'rhel9':
                                osSelected = params.RHEL9
                                break
                            case 'rhel10':
                                osSelected = params.RHEL10
                                break
                            case 'ubuntu20':
                                osSelected = params.UBUNTU20
                                break
                            case 'ubuntu22':
                                osSelected = params.UBUNTU22
                                break
                        }

                        return projectSelected && osSelected
                    }
                }

                agent {
                    label "${OS}"
                }

                stages {

                    stage('Checkout Source') {
                        steps {
                            deleteDir()

                            sh '''#!/usr/bin/env bash
set -euo pipefail

case "$PROJECT" in

    odp-upstream-hive)
        REPO_URL="https://github.com/acceldata-io/hive.git"
        BRANCH="ODP-main"
        ;;

    hive-upstream)
        REPO_URL="https://github.com/apache/hive.git"
        BRANCH="rel/release-4.1.0"
        ;;

    *)
        echo "Unknown project: $PROJECT"
        exit 1
        ;;
esac

echo "======================================"
echo "Project: $PROJECT"
echo "Operating System: $OS"
echo "Repository: $REPO_URL"
echo "Branch: $BRANCH"
echo "======================================"

git clone --single-branch \
    --branch "$BRANCH" \
    "$REPO_URL" source

cd source

echo "Checked out commit:"
git rev-parse HEAD

echo "Checked out branch/ref:"
git describe --tags --always
'''
                        }
                    }

                    stage('Verify Java and Maven') {
                        steps {
                            sh '''#!/usr/bin/env bash
set -euo pipefail

echo "Checking Java..."
java -version

JAVA_VERSION=$(java -version 2>&1 |
    awk -F '"' '/version/ {print $2; exit}')

case "$JAVA_VERSION" in
    17*)
        echo "Java 17 detected."
        ;;
    *)
        echo "ERROR: Java 17 is required. Found: $JAVA_VERSION"
        exit 1
        ;;
esac

echo "Checking Maven..."
mvn -version

MAVEN_VERSION=$(mvn -version |
    awk '/Apache Maven/ {print $3; exit}')

if [ "$MAVEN_VERSION" != "3.9.16" ]; then
    echo "ERROR: Maven 3.9.16 is required."
    echo "Found Maven: $MAVEN_VERSION"
    exit 1
fi

echo "Checking Git..."
git --version

echo "Environment validation successful."
'''
                        }
                    }

                    stage('Build and Run Unit Tests') {
                        steps {
                            dir('source') {
                                sh '''#!/usr/bin/env bash
set -euo pipefail

mkdir -p test-logs

echo "======================================"
echo "Starting Hive build and unit tests"
echo "Project: $PROJECT"
echo "OS: $OS"
echo "======================================"

set +e

mvn -B \
    -DskipTests=false \
    -Dmaven.test.skip=false \
    -Dsurefire.forkCount=4 \
    --fail-at-end \
    clean install \
    2>&1 | tee test-logs/hive-build-test.log

MAVEN_EXIT_CODE=${PIPESTATUS[0]}

set -e

echo "======================================"
echo "Checking test reports"
echo "======================================"

REPORT_COUNT=$(find . -type f \\( \
    -path '*/surefire-reports/TEST-*.xml' \
    -o \
    -path '*/failsafe-reports/TEST-*.xml' \
    \\) | wc -l | tr -d ' ')

echo "Total XML report files: $REPORT_COUNT"

if [ "$REPORT_COUNT" -eq 0 ] && [ "$MAVEN_EXIT_CODE" -eq 0 ]; then
    echo "ERROR: Maven succeeded but no test reports were generated."
    exit 2
fi

echo "Maven exit code: $MAVEN_EXIT_CODE"

exit "$MAVEN_EXIT_CODE"
'''
                            }
                        }

                        post {
                            always {
                                junit(
                                    testResults: 'source/**/target/surefire-reports/TEST-*.xml,source/**/target/failsafe-reports/TEST-*.xml',
                                    allowEmptyResults: true
                                )

                                archiveArtifacts(
                                    artifacts: 'source/test-logs/**,source/**/target/surefire-reports/**,source/**/target/failsafe-reports/**',
                                    allowEmptyArchive: true
                                )
                            }

                            success {
                                echo "${PROJECT} PASSED on ${OS}"
                            }

                            failure {
                                echo "${PROJECT} FAILED on ${OS}"
                            }
                        }
                    }
                }
            }
        }
    }
}

