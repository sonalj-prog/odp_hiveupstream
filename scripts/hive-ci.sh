#!/usr/bin/env bash
# Remote Hive build driver used by the Jenkinsfile.
# Local phases run on the Jenkins executor (usdc_runner) and SSH to the typed IP.
# Remote phases run on that IP. The executor is not the OS under test.
#
# If you change this file, regenerate the base64 copy inside the Jenkinsfile
# before updating the Jenkins job. The job script is stored inline and does
# not read this file from git.

set -euo pipefail

PHASE="${1:-}"

REQUIRED_JAVA_MAJOR="${REQUIRED_JAVA_MAJOR:-17}"
REQUIRED_MAVEN_VERSION="${REQUIRED_MAVEN_VERSION:-3.9.16}"
FORK_COUNT="${FORK_COUNT:-4}"

die() {
    printf 'ERROR: %s\n' "$*" >&2
    exit 1
}

ip_ok() {
    local ip="$1" octet
    [[ "$ip" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]] || return 1
    local IFS=.
    # shellcheck disable=SC2206
    local parts=($ip)
    [ "${#parts[@]}" -eq 4 ] || return 1
    for octet in "${parts[@]}"; do
        if [ "$((10#$octet))" -gt 255 ]; then
            return 1
        fi
    done
}

os_fields() {
    local file="$1"
    [ -r "$file" ] || die "Cannot read $file"
    ID=$(sed -n 's/^ID=//p' "$file" | head -n 1 | tr -d '"')
    VERSION_ID=$(sed -n 's/^VERSION_ID=//p' "$file" | head -n 1 | tr -d '"')
    ID_LIKE=$(sed -n 's/^ID_LIKE=//p' "$file" | head -n 1 | tr -d '"')
    PRETTY_NAME=$(sed -n 's/^PRETTY_NAME=//p' "$file" | head -n 1 | tr -d '"')
}

os_matches() {
    local file="$1" expected="$2"
    local ID="" VERSION_ID="" ID_LIKE="" PRETTY_NAME="" major
    os_fields "$file"
    major="${VERSION_ID%%.*}"
    case "$expected" in
        rhel8|rhel9|rhel10)
            local want="${expected#rhel}"
            if [ "$major" != "$want" ]; then
                printf 'BAD %s is %s, not RHEL %s\n' "${CLUSTER_IP:-the host}" "${PRETTY_NAME:-unknown}" "$want"
                return 1
            fi
            case " $ID $ID_LIKE " in
                *" rhel "*|*" centos "*|*" rocky "*|*" almalinux "*|*" ol "*)
                    if [ "$ID" != "rhel" ]; then
                        printf 'WARN %s is %s (accepted as the RHEL %s target)\n' "${CLUSTER_IP:-the host}" "${PRETTY_NAME:-$ID}" "$want"
                    else
                        printf 'OK %s\n' "${PRETTY_NAME:-RHEL $want}"
                    fi
                    return 0
                    ;;
            esac
            printf 'BAD %s is %s, not RHEL %s\n' "${CLUSTER_IP:-the host}" "${PRETTY_NAME:-unknown}" "$want"
            return 1
            ;;
        ubuntu20)
            if [ "$ID" = "ubuntu" ] && [ "$VERSION_ID" = "20.04" ]; then
                printf 'OK %s\n' "${PRETTY_NAME:-Ubuntu 20.04}"
                return 0
            fi
            printf 'BAD %s is %s, not Ubuntu 20.04\n' "${CLUSTER_IP:-the host}" "${PRETTY_NAME:-unknown}"
            return 1
            ;;
        ubuntu22)
            if [ "$ID" = "ubuntu" ] && [ "$VERSION_ID" = "22.04" ]; then
                printf 'OK %s\n' "${PRETTY_NAME:-Ubuntu 22.04}"
                return 0
            fi
            printf 'BAD %s is %s, not Ubuntu 22.04\n' "${CLUSTER_IP:-the host}" "${PRETTY_NAME:-unknown}"
            return 1
            ;;
        *)
            printf 'BAD unknown expected OS %s\n' "$expected"
            return 1
            ;;
    esac
}

self_test() {
    ip_ok "10.101.11.13" || die "10.101.11.13 should be a valid IP"
    if ip_ok "10.101.11.256"; then die "256 should be rejected"; fi
    if ip_ok "http://10.101.11.13"; then die "URL should be rejected"; fi
    if ip_ok "10.101.11.13,10.101.11.14"; then die "list should be rejected"; fi
    local tmp
    tmp=$(mktemp)
    printf '%s\n' 'ID="rhel"' 'VERSION_ID="8.10"' 'ID_LIKE="fedora"' 'PRETTY_NAME="Red Hat Enterprise Linux 8.10"' > "$tmp"
    os_matches "$tmp" rhel8 | grep -q '^OK ' || die "RHEL 8 fixture should match"
    if os_matches "$tmp" ubuntu22 >/dev/null; then die "RHEL fixture matched Ubuntu"; fi
    printf '%s\n' 'ID=ubuntu' 'VERSION_ID="22.04"' 'PRETTY_NAME="Ubuntu 22.04.5 LTS"' > "$tmp"
    os_matches "$tmp" ubuntu22 | grep -q '^OK ' || die "Ubuntu 22 fixture should match"
    if os_matches "$tmp" rhel8 >/dev/null; then die "Ubuntu fixture matched RHEL"; fi
    rm -f "$tmp"
    local src
    src=$(mktemp)
    printf '%s\n' '    assertNotNull(insertMessage.getFiles());' > "$src"
    patch_odp_assert_not_null "$src" >/dev/null
    grep -q '    Assert.assertNotNull(insertMessage.getFiles());' "$src" || die "patch should qualify assertNotNull"
    patch_odp_assert_not_null "$src" >/dev/null
    if grep -q 'Assert\.Assert\.' "$src"; then
        die "patch should not qualify assertNotNull twice"
    fi
    rm -f "$src"
    local pom
    pom=$(mktemp)
    cat > "$pom" << 'EOF'
    <version>4.1.0.3.3.6.6-SNAPSHOT</version>
    <artifactId>guice</artifactId>
    <version>4.1.0.3.3.6.6-SNAPSHOT</version>
    <artifactId>guice-multibindings</artifactId>
    <version>4.1.0.3.3.6.6-SNAPSHOT</version>
    <artifactId>guice-servlet</artifactId>
    <version>4.1.0.3.3.6.6-SNAPSHOT</version>
EOF
    patch_odp_qtest_guice "$pom" >/dev/null
    grep -q '<version>4.1.0.3.3.6.6-SNAPSHOT</version>' "$pom" || die "qtest patch removed the module version"
    [ "$(grep -c '<version>4.1.0</version>' "$pom")" = "3" ] || die "qtest patch should rewrite three Guice versions"
    rm -f "$pom"
    (PROJECT=jupyterhub-upstream-5-5-0; [ "$(jupyterhub_version)" = "5.5.0" ]) || die "jupyterhub_version should map 5-5-0 to 5.5.0"
    (PROJECT=celeborn-upstream-0-6-2; maven_component_project) || die "Celeborn should be a Maven component"
    (PROJECT=flink-upstream-2-2-1; maven_component_project) || die "Flink should be a Maven component"
    (PROJECT=spark-upstream-3-5-5; maven_component_project) || die "Spark should be a Maven component"
    (PROJECT=yunikorn-upstream-1-10-0; yunikorn_project) || die "YuniKorn should be the Go component"
    if (PROJECT=yunikorn-upstream-1-10-0; maven_component_project); then die "YuniKorn must not be a Maven component"; fi
    (PROJECT=gravitino-upstream-1-3-0; gradle_component_project) || die "Gravitino should be a Gradle component"
    (PROJECT=clickhouse-upstream-25-5-4-38; clickhouse_project) || die "ClickHouse should be the ClickHouse component"
    if (PROJECT=airflow-odp-3-2-2; maven_component_project); then die "Airflow must not be a Maven component"; fi
    if (PROJECT=gravitino-upstream-1-3-0; maven_component_project); then die "Gravitino must not be a Maven component"; fi
    local trino_pom
    trino_pom=$(mktemp)
    cat > "$trino_pom" << 'EOF'
                    <execution>
                        <id>package (webapp)</id>
                        <configuration>
                            <arguments>run package</arguments>
                        </configuration>
                    </execution>
                    <execution>
                        <id>check (webapp)</id>
                        <configuration>
                            <arguments>run check</arguments>
                        </configuration>
                    </execution>
                    <execution>
                        <id>check (webapp-preview)</id>
                        <configuration>
                            <arguments>run check</arguments>
                        </configuration>
                    </execution>
EOF
    patch_trino_web_ui_flow_check "$trino_pom" >/dev/null
    [ "$(grep -c '<skip>true</skip>' "$trino_pom")" = "2" ] || die "Trino Flow check skip should apply to both check executions"
    grep -A3 '<id>package (webapp)</id>' "$trino_pom" | grep -q '<skip>true</skip>' && die "Trino package execution must not be skipped"
    patch_trino_web_ui_flow_check "$trino_pom" >/dev/null
    [ "$(grep -c '<skip>true</skip>' "$trino_pom")" = "2" ] || die "Trino Flow check skip should be idempotent"
    rm -f "$trino_pom"
    local nifi_root nifi_pom
    nifi_root=$(mktemp -d)
    mkdir -p "$nifi_root/minifi/minifi-assembly"
    nifi_pom="$nifi_root/minifi/minifi-assembly/pom.xml"
    printf '%s\n' '<commons.daemon.mirror.url>https://repo1.maven.org/maven2/commons-daemon/commons-daemon/${commons.daemon.version}</commons.daemon.mirror.url>' > "$nifi_pom"
    patch_nifi_commons_daemon_mirror "$nifi_root" >/dev/null
    grep -q 'https://repo1.acceldata.dev/repository/odp-central/commons-daemon/' "$nifi_pom" || die "NiFi mirror rewrite should replace repo1.maven.org"
    patch_nifi_commons_daemon_mirror "$nifi_root" >/dev/null
    [ "$(grep -c 'repo1.maven.org' "$nifi_pom")" = "0" ] || die "NiFi mirror rewrite should be idempotent"
    rm -rf "$nifi_root"
    (COMPONENT_TEST_MODULES='flink-core,flink-runtime *'; component_tokens; [ "${#COMPONENT_TOKENS[@]}" = "3" ]) || die "component_tokens should split on spaces and commas"
    (COMPONENT_TEST_MODULES=''; component_tokens; [ "${#COMPONENT_TOKENS[@]}" = "0" ]) || die "empty COMPONENT_TEST_MODULES should give no tokens"
    printf 'self-test-ok\n'
}

# ODP-main calls assertNotNull on this one line without a static import.
# Every other call in the file is Assert.assertNotNull. testCompile fails,
# phase 1 exits 1, and no test runs. Qualifying this call lets hcatalog-unit
# compile. Apache Hive 4.1.0 does not have this line.
patch_odp_assert_not_null() {
    local f="$1"
    [ -f "$f" ] || return 0
    if ! grep -Eq '(^|[^A-Za-z_.])assertNotNull\(insertMessage\.getFiles\(\)\);' "$f"; then
        if grep -Fq 'Assert.assertNotNull(insertMessage.getFiles());' "$f"; then
            printf 'ODP hcatalog-unit assertNotNull is already qualified.\n'
        else
            printf 'WARN ODP hcatalog-unit patch target was not found. Test compile may still fail.\n'
        fi
        return 0
    fi
    local tmp
    tmp=$(mktemp)
    sed 's/\([^A-Za-z_.]\)assertNotNull(insertMessage\.getFiles());/\1Assert.assertNotNull(insertMessage.getFiles());/' "$f" > "$tmp"
    mv "$tmp" "$f"
    printf 'Patched TestDbNotificationListener: bare assertNotNull is now Assert.assertNotNull so hcatalog-unit compiles and tests can run.\n'
}

# itests/qtest hardcodes Guice, guice-multibindings, and guice-servlet at
# 4.1.0.3.3.6.6-SNAPSHOT. That is not a Guice release, so Maven asks Central,
# Central answers 429, and phase 1 stops before any test. Apache Hive 4.1.0
# uses 4.1.0. The module's own version stays on the ODP snapshot.
patch_odp_qtest_guice() {
    local f="$1" tmp count
    [ -f "$f" ] || return 0
    tmp=$(mktemp)
    awk '
        BEGIN { n = 0; g = 0 }
        $0 ~ /<artifactId>guice<\/artifactId>/ { g = 1 }
        $0 ~ /<artifactId>guice-multibindings<\/artifactId>/ { g = 1 }
        $0 ~ /<artifactId>guice-servlet<\/artifactId>/ { g = 1 }
        g && index($0, "<version>4.1.0.3.3.6.6-SNAPSHOT</version>") {
            sub(/4\.1\.0\.3\.3\.6\.6-SNAPSHOT/, "4.1.0")
            g = 0
            n++
        }
        { print }
        END { print n > "/dev/stderr" }
    ' "$f" > "$tmp" 2> "$tmp.count"
    count=$(tr -d '[:space:]' < "$tmp.count")
    mv "$tmp" "$f"
    rm -f "$tmp.count"
    if [ "$count" = "3" ]; then
        printf 'Patched itests/qtest Guice dependencies from 4.1.0.3.3.6.6-SNAPSHOT to 4.1.0.\n'
    elif [ "$count" = "0" ]; then
        printf 'ODP qtest Guice versions were already 4.1.0, or the bad version was not found.\n'
    else
        printf 'WARN patched %s qtest Guice versions; expected 3.\n' "$count"
    fi
}

# Surefire 3.5.1 calls EngineDiscoveryRequest.getOutputDirectoryProvider().
# ODP Hadoop brings an older JUnit Platform jar, discovery throws, and the
# reactor stops. Manage Platform 1.11.2 (the JUnit 5.11.2 line) in
# dependencyManagement only. A direct test-scoped dependency overrides the
# compile classpath and breaks hive-shims-common and hive-testutils.
patch_odp_junit_platform() {
    local f="$1" tmp
    [ -f "$f" ] || return 0
    if grep -q 'junit-platform-launcher' "$f"; then
        printf 'ODP root POM already manages junit-platform-launcher.\n'
        return 0
    fi
    tmp=$(mktemp)
    awk '
        /<dependencyManagement>/ { dm = 1 }
        dm && /<dependencies>/ {
            print
            print "      <dependency>"
            print "        <groupId>org.junit.platform</groupId>"
            print "        <artifactId>junit-platform-commons</artifactId>"
            print "        <version>1.11.2</version>"
            print "      </dependency>"
            print "      <dependency>"
            print "        <groupId>org.junit.platform</groupId>"
            print "        <artifactId>junit-platform-engine</artifactId>"
            print "        <version>1.11.2</version>"
            print "      </dependency>"
            print "      <dependency>"
            print "        <groupId>org.junit.platform</groupId>"
            print "        <artifactId>junit-platform-launcher</artifactId>"
            print "        <version>1.11.2</version>"
            print "      </dependency>"
            print "      <dependency>"
            print "        <groupId>org.junit.jupiter</groupId>"
            print "        <artifactId>junit-jupiter-engine</artifactId>"
            print "        <version>5.11.2</version>"
            print "      </dependency>"
            dm = 0
            n = 1
            next
        }
        { print }
        END { if (n != 1) exit 1 }
    ' "$f" > "$tmp" || {
        rm -f "$tmp"
        printf 'WARN could not pin JUnit Platform in the ODP root POM.\n'
        return 0
    }
    mv "$tmp" "$f"
    printf 'Patched ODP root POM: dependencyManagement pins JUnit Platform 1.11.2 so every module can discover tests.\n'
}

# dependencyManagement did not win on hive-standalone-metastore-server: Surefire
# 3.5.1 still loaded an older EngineDiscoveryRequest and aborted the module.
# A direct test dependency is nearest and wins. The same jars are added to the
# Surefire plugin classloader. This is not a parent <dependencies> entry, which
# is what broke hive-shims-common and hive-testutils in build 15.
patch_odp_metastore_surefire() {
    local root="$1" server pom tmp
    [ -d "$root" ] || return 0
    server="$root/standalone-metastore/metastore-server/pom.xml"
    pom="$root/pom.xml"
    if [ -f "$server" ] && ! grep -q 'junit-platform-launcher' "$server"; then
        tmp=$(mktemp)
        awk '
            /<artifactId>hive-standalone-metastore-server<\/artifactId>/ { mark = 1 }
            mark && /<dependencies>/ && !n {
                print
                print "      <dependency>"
                print "        <groupId>org.junit.platform</groupId>"
                print "        <artifactId>junit-platform-commons</artifactId>"
                print "        <version>1.11.2</version>"
                print "        <scope>test</scope>"
                print "      </dependency>"
                print "      <dependency>"
                print "        <groupId>org.junit.platform</groupId>"
                print "        <artifactId>junit-platform-engine</artifactId>"
                print "        <version>1.11.2</version>"
                print "        <scope>test</scope>"
                print "      </dependency>"
                print "      <dependency>"
                print "        <groupId>org.junit.platform</groupId>"
                print "        <artifactId>junit-platform-launcher</artifactId>"
                print "        <version>1.11.2</version>"
                print "        <scope>test</scope>"
                print "      </dependency>"
                print "      <dependency>"
                print "        <groupId>org.junit.jupiter</groupId>"
                print "        <artifactId>junit-jupiter-engine</artifactId>"
                print "        <version>5.11.2</version>"
                print "        <scope>test</scope>"
                print "      </dependency>"
                n = 1
                next
            }
            { print }
            END { if (n != 1) exit 1 }
        ' "$server" > "$tmp" || {
            rm -f "$tmp"
            printf 'WARN could not patch Hive Metastore Server test dependencies.\n'
            return 0
        }
        mv "$tmp" "$server"
        printf 'Patched Hive Metastore Server: test classpath uses JUnit Platform 1.11.2.\n'
    fi
}

# Child modules of one POM, skipping <profiles>. The itests profile is what
# turns the 55-module reactor into 75, so those modules must not be listed.
pom_child_modules() {
    awk '
        /<profiles>/ { depth++ }
        depth > 0 && /<\/profiles>/ { depth--; next }
        depth > 0 { next }
        /<modules>/ { mods = 1; next }
        /<\/modules>/ { mods = 0; next }
        mods && /<module>/ {
            line = $0
            sub(/^.*<module>/, "", line)
            sub(/<\/module>.*$/, "", line)
            gsub(/[ \t\r]/, "", line)
            if (line != "") print line
        }
    ' "$1"
}

# Reactor order for the default build: this POM, then each child, depth first.
# -N on each POM later keeps Maven from entering a child twice.
odp_reactor_poms() {
    local root="$1" pom base rel
    odp_reactor_visit "$root/pom.xml" "$root"
}

odp_reactor_visit() {
    local pom="$1" root="$2" base rel child
    [ -f "$pom" ] || return 0
    base=$(dirname "$pom")
    rel=${base#"$root"/}
    [ "$base" = "$root" ] && rel="."
    case "/$rel/" in
        */itests/*) return 0 ;;
    esac
    printf '%s\n' "$rel"
    while IFS= read -r child; do
        case "$child" in
            itests|itests/*) continue ;;
        esac
        odp_reactor_visit "$base/$child/pom.xml" "$root"
    done < <(pom_child_modules "$pom")
}

load_state() {
    [ -n "${STATE_DIR:-}" ] || die "STATE_DIR is not set"
    [ -f "$STATE_DIR/state.env" ] || die "SSH was not prepared for this combination"
    # shellcheck disable=SC1090
    . "$STATE_DIR/state.env"
}

ssh_opts() {
    SSH_CMD=(
        ssh
        -i "$KEY_COPY"
        -p "$SSH_PORT"
        -o IdentitiesOnly=yes
        -o BatchMode=yes
        -o ConnectTimeout=20
        -o ServerAliveInterval=30
        -o ServerAliveCountMax=20
        -o LogLevel=ERROR
        -o "StrictHostKeyChecking=${SSH_STRICT}"
        -o "UserKnownHostsFile=${KNOWN_HOSTS}"
    )
}

remote_exec() {
    load_state
    ssh_opts
    local cmd="$1"
    "${SSH_CMD[@]}" "$SSH_TARGET" "bash -lc $(printf '%q' "$cmd")"
}

write_job_env() {
    local dest="$1"
    umask 077
    cat > "$dest" << EOF
export PROJECT='$PROJECT'
export OS='$OS'
export CLUSTER_IP='$CLUSTER_IP'
export REPO_URL='$REPO_URL'
export REPO_REF='$REPO_REF'
export REMOTE_ROOT='$REMOTE_ROOT'
export FORK_COUNT='$FORK_COUNT'
export REQUIRED_JAVA_MAJOR='$REQUIRED_JAVA_MAJOR'
export REQUIRED_MAVEN_VERSION='$REQUIRED_MAVEN_VERSION'
export AIRFLOW_TEST_PATHS='${AIRFLOW_TEST_PATHS:-}'
export COMPONENT_TEST_MODULES='${COMPONENT_TEST_MODULES:-}'
export ALL_MODULES='${ALL_MODULES:-false}'
export BUILD_TAG='${BUILD_TAG:-manual}'
if [ -f "\$REMOTE_ROOT/tools-env.sh" ]; then . "\$REMOTE_ROOT/tools-env.sh"; fi
EOF
}

require_local_env() {
    [ -n "${PROJECT:-}" ] || die "PROJECT is not set"
    [ -n "${OS:-}" ] || die "OS is not set"
    [ -n "${CLUSTER_IP:-}" ] || die "CLUSTER_IP is not set"
    [ -n "${SSH_USER:-}" ] || die "SSH_USER is not set"
    [ -n "${SSH_PORT:-}" ] || die "SSH_PORT is not set"
    [ -n "${SSH_KEY:-}" ] || die "SSH_KEY is not set. Paste the PEM into SSH_PEM, or create Jenkins credential hive-cluster-ssh-key."
    [ -n "${REPO_URL:-}" ] || die "REPO_URL is not set"
    [ -n "${REPO_REF:-}" ] || die "REPO_REF is not set"
    [ -n "${STATE_DIR:-}" ] || die "STATE_DIR is not set"
    [ -n "${LOCAL_RESULTS:-}" ] || die "LOCAL_RESULTS is not set"
    ip_ok "$CLUSTER_IP" || die "CLUSTER_IP '$CLUSTER_IP' is not one IPv4 address"
    [[ "$SSH_USER" =~ ^[A-Za-z0-9._-]+$ ]] || die "SSH_USER '$SSH_USER' has unsupported characters"
    [[ "$SSH_PORT" =~ ^[0-9]+$ ]] || die "SSH_PORT '$SSH_PORT' is not a number"
    case "$PROJECT" in
        odp-upstream-hive|hive-upstream|pinot-odp|pinot-upstream|hbase-odp|hbase-upstream) ;;
        airflow-odp-2-8-3|airflow-upstream-2-8-3|airflow-odp-3-2-2|airflow-upstream-3-2-2|airflow-upstream-main) ;;
        celeborn-upstream-0-6-2|celeborn-upstream-0-6-3|flink-upstream-1-19-1|flink-upstream-2-2-1) ;;
        zookeeper-upstream-3-8-4|zookeeper-upstream-3-8-6) ;;
        kafka-upstream-2-8-2|kafka-upstream-3-7-2|kafka-upstream-4-3-0) ;;
        nifi-upstream-1-28-1|nifi-upstream-2-7-2) ;;
        ranger-upstream-2-5-0|ranger-upstream-2-9-0) ;;
        seatunnel-upstream-2-3-13) ;;
        spark-upstream-2-4-8|spark-upstream-3-5-5|spark-upstream-4-1-1|spark-rapids-upstream-26-02-2) ;;
        trino-upstream-472|trino-upstream-481|trino-gateway-upstream-15|trino-gateway-upstream-17) ;;
        trino-hadoop-apache-upstream-3-3-5-3|trino-hive-apache-upstream-3-1-2-23|trino-hive-jdbc-upstream-0-13-1-10) ;;
        polaris-upstream-1-7-0|bigtop-upstream-3-1-0|solr-upstream-8-11-3) ;;
        yunikorn-upstream-1-10-0) ;;
        ambari-upstream-3-0-0|druid-upstream-29-0-1|hadoop-upstream-3-3-6|knox-upstream-2-0-0|livy-upstream-0-8-0) ;;
        oozie-upstream-5-2-1|ozone-upstream-1-4-1|phoenix-upstream-5-2-1|tez-upstream-0-10-4|zeppelin-upstream-0-12-0) ;;
        cruise-control-upstream-2-5-84|cruise-control-upstream-2-5-137|sqoop-upstream-1-4-7) ;;
        main-camel-kafka-connector|main-druid|main-flink|main-hadoop|main-hbase|main-hbase-connectors|main-hive|main-hudi|main-kafka-connect-hdfs) ;;
        main-nifi|main-ambari|main-ambari-infra) ;;
        main-kinesis-kafka-connector|main-knox|main-livy|main-bigtop|main-oozie|main-ozone|main-phoenix|main-pinot|main-ranger) ;;
        main-spark|main-spark-rapids|main-tez|main-trino|main-trino-hadoop-apache|main-trino-hive-apache|main-trino-hive-jdbc|main-zeppelin|main-zookeeper) ;;
        main-kafka|main-kafka3|main-cruise-control|main-cruise-control3|main-solr|main-sqoop) ;;
        main-spark3) ;;
        gravitino-upstream-1-3-0|clickhouse-upstream-25-5-4-38) ;;
        registry-upstream-1-0-0-rc2) ;;
        jupyterhub-upstream-5-2-1|jupyterhub-upstream-5-5-0) ;;
        *) die "Unknown PROJECT '$PROJECT'" ;;
    esac
    local paths_re='^[A-Za-z0-9._/ -]*$'
    local paths="${AIRFLOW_TEST_PATHS:-}"
    [[ "$paths" =~ $paths_re ]] || die "AIRFLOW_TEST_PATHS may contain only letters, digits, . _ / - and spaces"
    case " $paths " in
        *" /"*|*..*) die "AIRFLOW_TEST_PATHS must be relative to the source root and must not contain .." ;;
    esac
    local ctm="${COMPONENT_TEST_MODULES:-}"
    local ctm_re='^[A-Za-z0-9._:,/*[:space:]-]*$'
    [[ "$ctm" =~ $ctm_re ]] || die "COMPONENT_TEST_MODULES may contain only letters, digits, . _ : , / * - and spaces"
    component_tokens
    local tok
    for tok in "${COMPONENT_TOKENS[@]+"${COMPONENT_TOKENS[@]}"}"; do
        case "$tok" in
            -*|*..*) die "COMPONENT_TEST_MODULES token '$tok' must not start with - or contain .." ;;
        esac
    done
}

scp_to() {
    load_state
    scp \
        -i "$KEY_COPY" \
        -P "$SSH_PORT" \
        -o IdentitiesOnly=yes \
        -o BatchMode=yes \
        -o ConnectTimeout=20 \
        -o LogLevel=ERROR \
        -o "StrictHostKeyChecking=${SSH_STRICT}" \
        -o "UserKnownHostsFile=${KNOWN_HOSTS}" \
        "$1" "${SSH_TARGET}:$2"
}

scp_from() {
    load_state
    scp \
        -i "$KEY_COPY" \
        -P "$SSH_PORT" \
        -o IdentitiesOnly=yes \
        -o BatchMode=yes \
        -o ConnectTimeout=20 \
        -o LogLevel=ERROR \
        -o "StrictHostKeyChecking=${SSH_STRICT}" \
        -o "UserKnownHostsFile=${KNOWN_HOSTS}" \
        "${SSH_TARGET}:$1" "$2"
}

phase_connect() {
    require_local_env
    [ -s "$SSH_KEY" ] || die "The SSH private key file is empty. Paste the full PEM into SSH_PEM."
    command -v ssh >/dev/null 2>&1 || die "ssh is not installed on the Jenkins executor"
    command -v scp >/dev/null 2>&1 || die "scp is not installed on the Jenkins executor"
    mkdir -p "$STATE_DIR" "$LOCAL_RESULTS"
    umask 077
    cp "$SSH_KEY" "$STATE_DIR/ssh-key"
    chmod 600 "$STATE_DIR/ssh-key"
    : > "$STATE_DIR/known_hosts"

    local strict="accept-new" probe
    probe=$(ssh -G -o StrictHostKeyChecking=accept-new localhost 2>&1 || true)
    if printf '%s' "$probe" | grep -q 'Bad configuration option'; then
        strict="no"
        printf 'OpenSSH does not support accept-new; using StrictHostKeyChecking=no for this run\n'
    fi

    cat > "$STATE_DIR/state.env" << EOF
KEY_COPY='$STATE_DIR/ssh-key'
KNOWN_HOSTS='$STATE_DIR/known_hosts'
SSH_STRICT='$strict'
SSH_PORT='$SSH_PORT'
SSH_TARGET='$SSH_USER@$CLUSTER_IP'
EOF

    load_state
    ssh_opts
    printf 'Connecting to %s port %s for %s / %s\n' "$SSH_TARGET" "$SSH_PORT" "$PROJECT" "$OS"
    if ! "${SSH_CMD[@]}" "$SSH_TARGET" true; then
        die "Cannot SSH to ${SSH_TARGET}:${SSH_PORT}. Check the IP, SSH_PEM, SSH_USER, and SSH_PORT."
    fi

    local remote_home safe_tag
    remote_home=$("${SSH_CMD[@]}" "$SSH_TARGET" 'printf %s "$HOME"')
    [ -n "$remote_home" ] || die "The remote account has no HOME directory"
    safe_tag=$(printf '%s' "${BUILD_TAG:-manual}" | tr -c 'A-Za-z0-9_.-' '_')
    REMOTE_ROOT="${remote_home}/hive-ci-jenkins/${safe_tag}/${PROJECT}-${OS}"
    printf "REMOTE_ROOT='%s'\n" "$REMOTE_ROOT" >> "$STATE_DIR/state.env"

    "${SSH_CMD[@]}" "$SSH_TARGET" "mkdir -p $(printf '%q' "$REMOTE_ROOT/results")"
    scp_to "$0" "${REMOTE_ROOT}/hive-ci.sh"
    write_job_env "$STATE_DIR/job.env"
    scp_to "$STATE_DIR/job.env" "${REMOTE_ROOT}/job.env"
    printf 'Remote work directory: %s\n' "$REMOTE_ROOT"
}

run_remote_phase() {
    load_state
    [ -n "${REMOTE_ROOT:-}" ] || die "REMOTE_ROOT was not recorded. The SSH connect stage did not finish."
    remote_exec ". $(printf '%q' "$REMOTE_ROOT/job.env") && bash $(printf '%q' "$REMOTE_ROOT/hive-ci.sh") remote-$1"
}

phase_check_os() {
    run_remote_phase check-os
}

phase_bootstrap_tools() {
    run_remote_phase bootstrap-tools
}

phase_verify_tools() {
    run_remote_phase verify-tools
}

phase_checkout() {
    run_remote_phase checkout
}

phase_build() {
    run_remote_phase build
}

phase_pack() {
    run_remote_phase pack
    load_state
    mkdir -p "$LOCAL_RESULTS"
    scp_from "${REMOTE_ROOT}/results.tgz" "$STATE_DIR/results.tgz"
    tar -xzf "$STATE_DIR/results.tgz" -C "$LOCAL_RESULTS" --strip-components=1
    printf 'Copied reports to %s\n' "$LOCAL_RESULTS"
}

phase_cleanup() {
    if [ -f "${STATE_DIR:-}/state.env" ]; then
        # shellcheck disable=SC1090
        . "$STATE_DIR/state.env"
        if [ -n "${REMOTE_ROOT:-}" ] && [ -n "${SSH_TARGET:-}" ]; then
            ssh_opts || true
            "${SSH_CMD[@]}" "$SSH_TARGET" "rm -rf $(printf '%q' "$REMOTE_ROOT")" || \
                printf 'WARNING: could not remove %s on the target\n' "$REMOTE_ROOT"
        fi
    fi
    if [ -n "${STATE_DIR:-}" ]; then
        rm -f "$STATE_DIR/ssh-key" "$STATE_DIR/known_hosts" "$STATE_DIR/job.env" "$STATE_DIR/results.tgz"
    fi
}

remote_check_os() {
    : "${OS:?}" "${CLUSTER_IP:?}" "${REMOTE_ROOT:?}"
    mkdir -p "$REMOTE_ROOT/results"
    os_matches /etc/os-release "$OS" | tee "$REMOTE_ROOT/results/os-check.txt"
}

abs_bin() {
    local bin resolved
    bin=$(command -v "$1") || return 1
    resolved=$(readlink -f "$bin" 2>/dev/null || true)
    if [ -n "$resolved" ]; then
        printf '%s\n' "$resolved"
    else
        printf '%s\n' "$bin"
    fi
}

file_sha256() {
    if command -v sha256sum >/dev/null 2>&1; then
        sha256sum "$1" | awk '{print $1}'
    else
        shasum -a 256 "$1" | awk '{print $1}'
    fi
}

try_package_git() {
    command -v sudo >/dev/null 2>&1 || return 1
    sudo -n true >/dev/null 2>&1 || return 1
    if command -v dnf >/dev/null 2>&1; then
        sudo -n dnf install -y git
    elif command -v yum >/dev/null 2>&1; then
        sudo -n yum install -y git
    elif command -v apt-get >/dev/null 2>&1; then
        sudo -n env DEBIAN_FRONTEND=noninteractive apt-get update
        sudo -n env DEBIAN_FRONTEND=noninteractive apt-get install -y git
    else
        return 1
    fi
}

install_user_git() {
    local tools="$1" arch archive actual dest
    arch=$(uname -m)
    [ "$arch" = "x86_64" ] || die "No user-level Git build for $arch. Install git with the OS package manager."
    archive="$tools/git-binaries.tar.gz"
    dest="$tools/git-bin"
    curl -fsSL --retry 3 -o "$archive" \
        "https://github.com/darkvertex/static-git/releases/download/2.56.0/git-binaries.linux-64bit.tar.gz" \
        || die "Could not download Git. Allow outbound HTTPS to github.com or install git with the OS package manager."
    actual=$(file_sha256 "$archive")
    [ "$actual" = "aa81cc80b721cf288eecd74032b34433a00fd3702c9731e19f2896d49db818b4" ] \
        || die "Git archive checksum mismatch; refusing to install"
    mkdir -p "$dest"
    tar -xzf "$archive" -C "$dest" git
    rm -f "$archive"
    chmod 755 "$dest/git"
    "$dest/git" --version >/dev/null || die "Downloaded Git did not run"
    export PATH="$dest:$PATH"
    hash -r
}

java_major_of() {
    local v m
    v=$("$1" -version 2>&1 | awk -F '"' '/version/ {print $2; exit}')
    m="${v%%.*}"
    if [ "$m" = "1" ]; then
        m=$(printf '%s' "$v" | cut -d. -f2)
    fi
    printf '%s' "$m"
}

# Components run at the same time on the same host and need different Java and
# Maven. Each run keeps its own PATH file under its own REMOTE_ROOT, so one
# component can never change the Java another component is using. Installed
# JDKs and Maven under ~/hive-ci-tools are shared and are reused, never
# deleted, and a lock keeps two runs from downloading the same one together.
remote_bootstrap_tools() {
    if airflow_project; then
        airflow_bootstrap_tools
        return
    fi
    if jupyterhub_project; then
        jupyterhub_bootstrap_tools
        return
    fi
    if clickhouse_project; then
        clickhouse_bootstrap_tools
        return
    fi
    if yunikorn_project; then
        yunikorn_bootstrap_tools
        return
    fi
    # Gradle components (Gravitino) set no Maven version, so Maven is optional here.
    : "${REQUIRED_JAVA_MAJOR:?}"
    local tools="$HOME/hive-ci-tools"
    local env_file="${REMOTE_ROOT:-$tools}/tools-env.sh"
    local java_home="" maven_bin="" git_bin=""
    mkdir -p "$tools"
    exec 9>"$tools/.bootstrap.lock"
    if command -v flock >/dev/null 2>&1; then
        flock 9
    fi

    command -v curl >/dev/null 2>&1 || die "curl is required on the target to download Java, Maven, and Git"
    command -v tar >/dev/null 2>&1 || die "tar is required on the target"

    local java_version="" java_major=""
    if command -v java >/dev/null 2>&1; then
        java_version=$(java -version 2>&1 | awk -F '"' '/version/ {print $2; exit}')
        java_major="${java_version%%.*}"
        [ "$java_major" = "1" ] && java_major=$(printf '%s' "$java_version" | cut -d. -f2)
    fi

    # Prefer a real JDK (javac present). RHEL's java often lives under jre/bin,
    # which made Celeborn/ZooKeeper fail with "No compiler is provided" / missing javac.
    resolve_jdk_home() {
        local candidate="$1" parent
        if [ -x "$candidate/bin/javac" ]; then
            printf '%s\n' "$candidate"
            return 0
        fi
        # .../jre -> sibling or parent JDK
        if [ "$(basename "$candidate")" = "jre" ]; then
            parent=$(dirname "$candidate")
            if [ -x "$parent/bin/javac" ]; then
                printf '%s\n' "$parent"
                return 0
            fi
        fi
        return 1
    }

    if [ "$java_major" = "$REQUIRED_JAVA_MAJOR" ]; then
        printf 'Java %s already on PATH; not installing.\n' "$java_version"
        java_home=$(dirname "$(dirname "$(abs_bin java)")")
        if ! java_home=$(resolve_jdk_home "$java_home"); then
            printf 'PATH Java %s is a JRE without javac; installing a user-level JDK under %s\n' \
                "$java_version" "$tools"
            java_major=""
        else
            export JAVA_HOME="$java_home"
            export PATH="$java_home/bin:$PATH"
            hash -r
        fi
    fi
    if [ "$java_major" != "$REQUIRED_JAVA_MAJOR" ]; then
        printf 'Java %s is required; found "%s". Installing a user-level JDK under %s\n' \
            "$REQUIRED_JAVA_MAJOR" "${java_version:-none}" "$tools"
        local arch jdk_arch
        arch=$(uname -m)
        case "$arch" in
            x86_64) jdk_arch=x64 ;;
            aarch64) jdk_arch=aarch64 ;;
            *) die "No JDK mapping for architecture $arch" ;;
        esac
        local jdk_archive="$tools/jdk-${REQUIRED_JAVA_MAJOR}.tar.gz"
        java_home="$tools/jdk-${REQUIRED_JAVA_MAJOR}"
        if [ -x "$java_home/bin/javac" ] && [ "$(java_major_of "$java_home/bin/java")" = "$REQUIRED_JAVA_MAJOR" ]; then
            printf 'Reusing JDK %s already installed at %s\n' "$REQUIRED_JAVA_MAJOR" "$java_home"
        else
        curl -fsSL --retry 3 -o "$jdk_archive" \
            "https://api.adoptium.net/v3/binary/latest/${REQUIRED_JAVA_MAJOR}/ga/linux/${jdk_arch}/jdk/hotspot/normal/eclipse" \
            || die "Could not download Temurin JDK ${REQUIRED_JAVA_MAJOR} from api.adoptium.net. Allow outbound HTTPS or install Java ${REQUIRED_JAVA_MAJOR} system-wide."
        rm -rf "$java_home" && mkdir -p "$java_home"
        tar -xzf "$jdk_archive" -C "$java_home" --strip-components=1
        rm -f "$jdk_archive"
        fi
        export JAVA_HOME="$java_home"
        export PATH="$java_home/bin:$PATH"
        hash -r
        "$java_home/bin/java" -version
    fi

    if [ -z "${REQUIRED_MAVEN_VERSION:-}" ]; then
        printf 'No Maven version is set for %s (Gradle build). Maven is not installed.\n' "$PROJECT"
    else
    local mvn_version=""
    if command -v mvn >/dev/null 2>&1; then
        mvn_version=$(mvn -version 2>/dev/null | awk '/Apache Maven/ {print $3; exit}')
    fi
    if [ "$mvn_version" = "$REQUIRED_MAVEN_VERSION" ]; then
        printf 'Maven %s already on PATH; not installing.\n' "$mvn_version"
        maven_bin=$(dirname "$(abs_bin mvn)")
    else
        printf 'Maven %s is required; found "%s". Installing under %s\n' \
            "$REQUIRED_MAVEN_VERSION" "${mvn_version:-none}" "$tools"
        if [ -x "$tools/apache-maven-${REQUIRED_MAVEN_VERSION}/bin/mvn" ]; then
            printf 'Reusing Maven %s already installed under %s\n' "$REQUIRED_MAVEN_VERSION" "$tools"
            maven_bin="$tools/apache-maven-${REQUIRED_MAVEN_VERSION}/bin"
            export PATH="$maven_bin:$PATH"
            hash -r
        else
        local base="https://archive.apache.org/dist/maven/maven-3/${REQUIRED_MAVEN_VERSION}/binaries"
        local name="apache-maven-${REQUIRED_MAVEN_VERSION}-bin.tar.gz"
        curl -fsSL --retry 3 -o "$tools/$name" "$base/$name" \
            || die "Could not download Maven ${REQUIRED_MAVEN_VERSION} from archive.apache.org"
        curl -fsSL --retry 3 -o "$tools/$name.sha512" "$base/$name.sha512" \
            || die "Could not download the Maven SHA-512 checksum"
        local expected actual
        expected=$(awk '{print $1; exit}' "$tools/$name.sha512")
        if command -v sha512sum >/dev/null 2>&1; then
            actual=$(sha512sum "$tools/$name" | awk '{print $1}')
        else
            actual=$(shasum -a 512 "$tools/$name" | awk '{print $1}')
        fi
        [ -n "$expected" ] && [ "$expected" = "$actual" ] || die "Maven archive checksum mismatch; refusing to install"
        rm -rf "$tools/apache-maven-${REQUIRED_MAVEN_VERSION}"
        tar -xzf "$tools/$name" -C "$tools"
        rm -f "$tools/$name" "$tools/$name.sha512"
        maven_bin="$tools/apache-maven-${REQUIRED_MAVEN_VERSION}/bin"
        export PATH="$maven_bin:$PATH"
        hash -r
        mvn -version | head -n 1
        fi
    fi
    fi

    if command -v git >/dev/null 2>&1; then
        printf 'Git already on PATH: %s\n' "$(git --version)"
    else
        printf 'Git is not installed. Trying the OS package, then a user-level Git under %s\n' "$tools"
        if ! try_package_git; then
            install_user_git "$tools"
        fi
        hash -r
        command -v git >/dev/null 2>&1 || die "git is still not on PATH"
        git --version
    fi
    git_bin=$(dirname "$(abs_bin git)")

    if command -v flock >/dev/null 2>&1; then
        flock -u 9
    fi
    exec 9>&-

    umask 077
    {
        printf 'export JAVA_HOME=%q\n' "$java_home"
        if [ -n "$maven_bin" ]; then
            printf 'export PATH=%q:%q:%q:"$PATH"\n' "$java_home/bin" "$maven_bin" "$git_bin"
        else
            printf 'export PATH=%q:%q:"$PATH"\n' "$java_home/bin" "$git_bin"
        fi
    } > "$env_file"
    # shellcheck disable=SC1090
    . "$env_file"
    hash -r
    printf 'Tool bootstrap finished. Environment file: %s\n' "$env_file"
}

remote_verify_tools() {
    if airflow_project; then
        airflow_verify_tools
        return
    fi
    if jupyterhub_project; then
        jupyterhub_verify_tools
        return
    fi
    if clickhouse_project; then
        clickhouse_verify_tools
        return
    fi
    if yunikorn_project; then
        yunikorn_verify_tools
        return
    fi
    : "${REMOTE_ROOT:?}" "${REQUIRED_JAVA_MAJOR:?}"
    mkdir -p "$REMOTE_ROOT/results"
    local out="$REMOTE_ROOT/results/environment.properties"
    {
        printf 'hostname=%s\n' "$(hostname)"
        printf 'cluster_ip=%s\n' "$CLUSTER_IP"
        printf 'os=%s\n' "$OS"
        printf 'project=%s\n' "$PROJECT"
    } > "$out"

    command -v java >/dev/null 2>&1 || die "java is not on PATH for ${USER:-the SSH user}. Install JDK ${REQUIRED_JAVA_MAJOR}."
    java -version
    local java_version major
    java_version=$(java -version 2>&1 | awk -F '"' '/version/ {print $2; exit}')
    major="${java_version%%.*}"
    [ "$major" = "1" ] && major=$(printf '%s' "$java_version" | cut -d. -f2)
    printf 'java_version=%s\n' "$java_version" >> "$out"
    [ "$major" = "$REQUIRED_JAVA_MAJOR" ] || die "Java ${REQUIRED_JAVA_MAJOR} is required. Found ${java_version}."

    if [ -n "${REQUIRED_MAVEN_VERSION:-}" ]; then
    command -v mvn >/dev/null 2>&1 || die "mvn is not on PATH. Install Maven ${REQUIRED_MAVEN_VERSION}."
    mvn -version
    local maven_version maven_java maven_java_major
    maven_version=$(mvn -version | awk '/Apache Maven/ {print $3; exit}')
    maven_java=$(mvn -version | awk -F ': ' '/^Java version/ {split($2, a, ","); print a[1]; exit}')
    maven_java_major="${maven_java%%.*}"
    # Java 8 reports itself as 1.8.0_x.
    [ "$maven_java_major" = "1" ] && maven_java_major=$(printf '%s' "$maven_java" | cut -d. -f2)
    printf 'maven_version=%s\n' "$maven_version" >> "$out"
    printf 'maven_java=%s\n' "$maven_java" >> "$out"
    [ "$maven_version" = "$REQUIRED_MAVEN_VERSION" ] || die "Maven ${REQUIRED_MAVEN_VERSION} is required. Found ${maven_version}."
    [ "$maven_java_major" = "$REQUIRED_JAVA_MAJOR" ] || die "Maven is running on Java ${maven_java}, not ${REQUIRED_JAVA_MAJOR}."
    fi

    command -v git >/dev/null 2>&1 || die "git is not installed on the target"
    git --version
    command -v tar >/dev/null 2>&1 || die "tar is not installed on the target"
    printf 'git_version=%s\n' "$(git --version | awk '{print $3}')" >> "$out"
    printf 'Tools accepted: Java %s, Maven %s\n' "$java_version" "$maven_version"
}

remote_checkout() {
    : "${REMOTE_ROOT:?}" "${REPO_URL:?}" "${REPO_REF:?}"
    mkdir -p "$REMOTE_ROOT/results"
    rm -rf "$REMOTE_ROOT/source"
    local attempt
    for attempt in 1 2; do
        if git clone --single-branch --depth 1 --branch "$REPO_REF" "$REPO_URL" "$REMOTE_ROOT/source"; then
            break
        fi
        [ "$attempt" = "2" ] && die "git clone of ${REPO_URL} ref ${REPO_REF} failed"
        printf 'git clone failed, retrying once\n'
        rm -rf "$REMOTE_ROOT/source"
        sleep 5
    done
    local sha
    sha=$(git -C "$REMOTE_ROOT/source" rev-parse HEAD)
    {
        printf 'repository=%s\n' "$REPO_URL"
        printf 'ref=%s\n' "$REPO_REF"
        printf 'commit=%s\n' "$sha"
    } > "$REMOTE_ROOT/results/source.properties"
    printf 'Checked out %s at %s\n' "$REPO_REF" "$sha"
    if [ "${PROJECT:-}" = "odp-upstream-hive" ]; then
        patch_odp_assert_not_null "$REMOTE_ROOT/source/itests/hcatalog-unit/src/test/java/org/apache/hive/hcatalog/listener/TestDbNotificationListener.java"
        patch_odp_qtest_guice "$REMOTE_ROOT/source/itests/qtest/pom.xml"
        patch_odp_junit_platform "$REMOTE_ROOT/source/pom.xml"
        patch_odp_metastore_surefire "$REMOTE_ROOT/source"
    fi
    if clickhouse_project; then
        clickhouse_submodules
    fi
    case "${PROJECT:-}" in
        trino-upstream-*|main-trino)
            if glibc_older_than_229; then
                patch_trino_web_ui_flow_check "$REMOTE_ROOT/source/core/trino-web-ui/pom.xml"
            fi
            ;;
        nifi-upstream-*|main-nifi)
            patch_nifi_commons_daemon_mirror "$REMOTE_ROOT/source"
            ;;
        livy-upstream-*|main-livy)
            patch_livy_incubator_disclaimer "$REMOTE_ROOT/source/pom.xml"
            ;;
        sqoop-upstream-*|main-sqoop)
            patch_sqoop_maven_repos "$REMOTE_ROOT/source"
            ;;
        hadoop-upstream-*|main-hadoop)
            patch_hadoop_catalog_yarn "$REMOTE_ROOT/source"
            ;;
    esac
}

# Trino 472 Flow's Linux binary needs GLIBC_2.29. RHEL 8 ships 2.28, so
# `npm run check` dies after the web UI jars are already built and Maven
# never reaches the unit tests. Packaging still runs.
glibc_older_than_229() {
    local ver
    ver=$(ldd --version 2>/dev/null | awk 'NR==1 { print $NF; exit }')
    [ -n "$ver" ] || return 1
    awk -v v="$ver" 'BEGIN {
        split(v, a, ".")
        if (a[1] + 0 < 2) exit 0
        if (a[1] + 0 > 2) exit 1
        if (a[2] + 0 < 29) exit 0
        exit 1
    }'
}

patch_trino_web_ui_flow_check() {
    local pom="$1" tmp
    [ -f "$pom" ] || return 0
    if grep -Fq 'hive-ci: skip flow check on glibc < 2.29' "$pom"; then
        printf 'Trino web UI Flow check is already skipped.\n'
        return 0
    fi
    tmp=$(mktemp)
    awk '
        BEGIN { in_check = 0; inserted = 0 }
        $0 ~ /<id>check \(webapp/ { in_check = 1 }
        in_check && $0 ~ /<configuration>/ && !inserted {
            print
            print "                            <skip>true</skip>"
            print "                            <!-- hive-ci: skip flow check on glibc < 2.29 -->"
            inserted = 1
            next
        }
        $0 ~ /<\/execution>/ { in_check = 0; inserted = 0 }
        { print }
    ' "$pom" > "$tmp"
    mv "$tmp" "$pom"
    grep -Fq 'hive-ci: skip flow check on glibc < 2.29' "$pom" || die "Trino web UI Flow check skip was not applied"
    printf 'Skipped Trino web UI Flow checks: Flow needs GLIBC_2.29 and this host is older. Web UI packaging still runs.\n'
}

# NiFi minifi-assembly downloads commons-daemon with Ant <get> from
# repo1.maven.org. That host returns HTTP 429 for these test machines, and the
# whole reactor then stops before unit tests. Point the download at the same
# Acceldata mirror Maven already uses.
patch_nifi_commons_daemon_mirror() {
    local src="$1" pom
    pom=$(find "$src" -path '*/minifi-assembly/pom.xml' -print | head -n 1)
    [ -n "$pom" ] && [ -f "$pom" ] || return 0
    if grep -Fq 'https://repo1.acceldata.dev/repository/odp-central/commons-daemon/' "$pom"; then
        printf 'NiFi commons-daemon download already uses the Acceldata mirror.\n'
        return 0
    fi
    grep -Fq 'https://repo1.maven.org/maven2/commons-daemon/' "$pom" || return 0
    local tmp
    tmp=$(mktemp)
    sed 's#https://repo1.maven.org/maven2/commons-daemon/#https://repo1.acceldata.dev/repository/odp-central/commons-daemon/#g' "$pom" > "$tmp"
    mv "$tmp" "$pom"
    grep -Fq 'https://repo1.acceldata.dev/repository/odp-central/commons-daemon/' "$pom" \
        || die "NiFi commons-daemon mirror rewrite failed"
    printf 'NiFi commons-daemon download now uses the Acceldata Maven mirror.\n'
}

# Livy 0.8.0-incubating still asks for apache-incubator-disclaimer-resource-bundle
# 1.2-SNAPSHOT. That snapshot was removed from repository.apache.org, so the
# parent POM never finishes process-resource-bundles. 1.5 is the first release
# still published on Maven Central.
patch_livy_incubator_disclaimer() {
    local pom="$1" tmp
    [ -f "$pom" ] || return 0
    if grep -Fq 'apache-incubator-disclaimer-resource-bundle:1.5' "$pom"; then
        printf 'Livy incubator disclaimer bundle is already 1.5.\n'
        return 0
    fi
    grep -Fq 'apache-incubator-disclaimer-resource-bundle:1.2-SNAPSHOT' "$pom" || return 0
    tmp=$(mktemp)
    sed 's/apache-incubator-disclaimer-resource-bundle:1.2-SNAPSHOT/apache-incubator-disclaimer-resource-bundle:1.5/g' "$pom" > "$tmp"
    mv "$tmp" "$pom"
    grep -Fq 'apache-incubator-disclaimer-resource-bundle:1.5' "$pom" \
        || die "Livy incubator disclaimer rewrite failed"
    printf 'Livy incubator disclaimer bundle now uses released 1.5 instead of missing 1.2-SNAPSHOT.\n'
}

# Sqoop 1.4.7 Ant downloads Ivy from repo2.maven.org. That hostname does not
# resolve on these test machines. Point Ant <get> and Ivy at the Acceldata mirror.
patch_sqoop_maven_repos() {
    local src="$1" file tmp
    local mirror="https://repo1.acceldata.dev/repository/odp-central"
    for file in "$src/build.xml" "$src/ivy/ivysettings.xml"; do
        [ -f "$file" ] || continue
        if grep -Fq "$mirror" "$file" && ! grep -Eq 'repo2\.maven\.org|repo1\.maven\.org' "$file"; then
            continue
        fi
        tmp=$(mktemp)
        sed -e "s#http://repo2.maven.org/maven2#${mirror}#g" \
            -e "s#https://repo2.maven.org/maven2#${mirror}#g" \
            -e "s#http://repo1.maven.org/maven2#${mirror}#g" \
            -e "s#https://repo1.maven.org/maven2#${mirror}#g" \
            "$file" > "$tmp"
        mv "$tmp" "$file"
    done
    grep -Fq "$mirror/org/apache/ivy/ivy/" "$src/build.xml" \
        || die "Sqoop Ivy download was not pointed at the Acceldata mirror"
    printf 'Sqoop Ivy and Maven downloads now use the Acceldata mirror.\n'
}

# Hadoop 3.3.6 catalog-webapp runs yarn with Node 12. Current apidoc
# dependencies require Node >= 14, so yarn exits 1 on engine checks. Ignore
# engines for this packaging step; the unit tests do not run those CLIs.
patch_hadoop_catalog_yarn() {
    local src="$1"
    local pom yarnrc
    pom=$(find "$src" -path '*/hadoop-yarn-applications-catalog-webapp/pom.xml' -print | head -n 1)
    yarnrc=$(find "$src" -path '*/hadoop-yarn-applications-catalog-webapp/.yarnrc' -print | head -n 1)
    [ -n "$pom" ] && [ -f "$pom" ] || return 0
    if ! grep -Fq 'hive-ci: ignore yarn engines on Node 12' "$pom"; then
        local tmp
        tmp=$(mktemp)
        awk '
            BEGIN { in_yarn = 0; inserted = 0 }
            $0 ~ /<id>yarn install<\/id>/ { in_yarn = 1 }
            in_yarn && $0 ~ /<\/execution>/ && !inserted {
                print "                        <configuration>"
                print "                            <arguments>install --ignore-engines</arguments>"
                print "                            <!-- hive-ci: ignore yarn engines on Node 12 -->"
                print "                        </configuration>"
                inserted = 1
                in_yarn = 0
            }
            { print }
        ' "$pom" > "$tmp"
        mv "$tmp" "$pom"
        grep -Fq 'hive-ci: ignore yarn engines on Node 12' "$pom" \
            || die "Hadoop catalog-webapp yarn engine skip was not applied"
    fi
    if [ -n "$yarnrc" ] && [ -f "$yarnrc" ] && ! grep -Fq -- '--ignore-engines true' "$yarnrc"; then
        printf '\n--ignore-engines true\n' >> "$yarnrc"
    fi
    printf 'Hadoop catalog-webapp yarn install ignores Node engine checks.\n'
}

# ODP images put Hadoop YARN on PATH as /usr/bin/yarn. frontend-maven-plugin
# runs the yarn goal from its own install, but a PATH collision still breaks
# helper scripts. Prefer a real Yarn 1 binary when the host yarn is Hadoop.
ensure_yarnpkg_on_path() {
    local bindir="${REMOTE_ROOT:?}/jsbin" yarn_bin=""
    mkdir -p "$bindir"
    if command -v yarn >/dev/null 2>&1; then
        yarn_bin=$(command -v yarn)
        if yarn --version 2>/dev/null | grep -Eq '^[0-9]+\.[0-9]+'; then
            printf 'Yarn on PATH is already Yarn pkg: %s\n' "$yarn_bin"
            return 0
        fi
        printf 'Host yarn is Hadoop YARN (%s). Hiding it for this JavaScript build.\n' "$yarn_bin"
    fi
    cat > "$bindir/yarn" << EOF
#!/bin/sh
# Prefer Yarn installed by frontend-maven-plugin. Never hand off to Hadoop YARN.
found=\$(find "$REMOTE_ROOT/source" -path '*/node/yarn/*/bin/yarn' -type f 2>/dev/null | head -n 1)
if [ -n "\$found" ] && [ -x "\$found" ]; then
    exec "\$found" "\$@"
fi
echo "yarnpkg is not installed yet" >&2
exit 127
EOF
    chmod 755 "$bindir/yarn"
    export PATH="$bindir:$PATH"
    hash -r
    printf 'JavaScript yarn wrapper is first on PATH: %s\n' "$bindir/yarn"
}

# Ranger antrun calls python3. Zeppelin tests call python. Some RHEL 8 hosts
# have neither on PATH, and a missing python leaves Zeppelin interpreter tests
# hung. Use the host interpreter when it exists, otherwise install CPython
# with the uv already used by the Airflow jobs.
ensure_python_cmds() {
    local bindir="${REMOTE_ROOT:?}/pybin" py3="" uv_bin=""
    mkdir -p "$bindir"
    if command -v python3 >/dev/null 2>&1; then
        py3=$(command -v python3)
    else
        uv_bin="$HOME/hive-ci-tools/uv-0.13.9/uv"
        if [ ! -x "$uv_bin" ]; then
            uv_bin=$(command -v uv || true)
        fi
        [ -n "$uv_bin" ] && [ -x "$uv_bin" ] || die "python3 is missing and uv is not installed to provide it"
        export UV_PYTHON_INSTALL_DIR="${UV_PYTHON_INSTALL_DIR:-$HOME/hive-ci-tools/uv-python}"
        "$uv_bin" python install 3.11 >/dev/null
        py3=$("$uv_bin" python find 3.11) || die "uv could not install Python 3.11"
    fi
    [ -x "$py3" ] || die "Python interpreter is not executable: $py3"
    if ! command -v python3 >/dev/null 2>&1; then
        ln -sfn "$py3" "$bindir/python3"
    fi
    if ! command -v python >/dev/null 2>&1; then
        printf '#!/bin/sh\nexec "%s" "$@"\n' "$py3" > "$bindir/python"
        chmod 755 "$bindir/python"
    fi
    export PATH="$bindir:$PATH"
    hash -r
    command -v python3 >/dev/null 2>&1 || die "python3 is still not on PATH"
    command -v python >/dev/null 2>&1 || die "python is still not on PATH"
    printf 'Python for this run: python3=%s python=%s\n' "$(command -v python3)" "$(command -v python)"
}

# Oozie 5.2.1 resolves org.glassfish.jaxb:txw2:2.4.0-b180608.0325 through the
# jax-maven-plugin. That build was removed from Maven Central and from the
# Acceldata mirror, so phase 1 stops at oozie-fluent-job-api. Install the
# nearest published txw2 under the missing coordinates in this run's repo.
ensure_oozie_txw2() {
    local repo="$1" settings="$2" missing="2.4.0-b180608.0325" donor="2.4.0-b180830.0438"
    local base="https://repo1.acceldata.dev/repository/odp-central/org/glassfish/jaxb/txw2"
    local work jar
    if curl -fsSL --max-time 20 -o /dev/null "$base/$missing/txw2-$missing.pom" >/dev/null 2>&1; then
        printf 'txw2 %s is available from the Acceldata mirror.\n' "$missing"
        return 0
    fi
    work="$REMOTE_ROOT/txw2-shim"
    mkdir -p "$work" "$repo"
    jar="$work/txw2-$donor.jar"
    if [ ! -f "$jar" ]; then
        curl -fsSL --retry 4 --retry-delay 5 -o "$jar" "$base/$donor/txw2-$donor.jar" \
            || die "Could not download txw2 $donor to stand in for missing $missing"
    fi
    mvn -B -ntp -q --settings="$settings" "-Dmaven.repo.local=$repo" \
        org.apache.maven.plugins:maven-install-plugin:3.1.1:install-file \
        -Dfile="$jar" \
        -DgroupId=org.glassfish.jaxb \
        -DartifactId=txw2 \
        -Dversion="$missing" \
        -Dpackaging=jar \
        || die "Could not install txw2 shim $missing into $repo"
    printf 'Installed txw2 %s as missing %s in %s\n' "$donor" "$missing" "$repo"
}

# Ranger 2.5.0 kylin-plugin depends on Kylin 4.0.4, whose POM lists
# repo.spring.io/libs-snapshot. That host now returns HTTP 401, and Maven
# treats 401 as a hard failure even when the artifact lives elsewhere.
# RoaringBitmap 0.7.36-os-kylin-r1 is also gone from public repos. Install the
# published 0.7.36 bits under the Kylin coordinates in this run's repo.
ensure_ranger_kylin_artifacts() {
    local repo="$1" settings="$2"
    local work="$REMOTE_ROOT/kylin-shim"
    local base="https://repo1.acceldata.dev/repository/odp-central"
    local roaring_ver="0.7.36" kylin_ver="0.7.36-os-kylin-r1"
    mkdir -p "$work" "$repo"
    if [ ! -f "$work/RoaringBitmap-$roaring_ver.jar" ]; then
        curl -fsSL --retry 4 --retry-delay 5 -o "$work/RoaringBitmap-$roaring_ver.jar" \
            "$base/org/roaringbitmap/RoaringBitmap/$roaring_ver/RoaringBitmap-$roaring_ver.jar" \
            || die "Could not download RoaringBitmap $roaring_ver to stand in for $kylin_ver"
    fi
    if [ ! -f "$work/RoaringBitmap-$roaring_ver.pom" ]; then
        curl -fsSL --retry 4 --retry-delay 5 -o "$work/RoaringBitmap-$roaring_ver.pom" \
            "$base/org/roaringbitmap/RoaringBitmap/$roaring_ver/RoaringBitmap-$roaring_ver.pom" \
            || die "Could not download RoaringBitmap $roaring_ver POM"
    fi
    mvn -B -ntp -q --settings="$settings" "-Dmaven.repo.local=$repo" \
        org.apache.maven.plugins:maven-install-plugin:3.1.1:install-file \
        -Dfile="$work/RoaringBitmap-$roaring_ver.jar" \
        -DpomFile="$work/RoaringBitmap-$roaring_ver.pom" \
        -DgroupId=org.roaringbitmap \
        -DartifactId=RoaringBitmap \
        -Dversion="$kylin_ver" \
        -Dpackaging=jar \
        || die "Could not install RoaringBitmap shim $kylin_ver into $repo"
    printf 'Installed RoaringBitmap %s as missing %s in %s\n' "$roaring_ver" "$kylin_ver" "$repo"
}

write_central_mirror_settings() {
    local dest="$1"
    cat > "$dest" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<settings>
  <mirrors>
    <mirror>
      <id>acceldata-central-mirror</id>
      <name>Acceldata mirror of Maven Central</name>
      <url>https://repo1.acceldata.dev/repository/odp-central/</url>
      <mirrorOf>central</mirrorOf>
    </mirror>
    <mirror>
      <id>acceldata-spring-snapshots-bypass</id>
      <name>Avoid repo.spring.io HTTP 401 during dependency resolution</name>
      <url>https://repo1.acceldata.dev/repository/odp-central/</url>
      <mirrorOf>spring-snapshots</mirrorOf>
    </mirror>
  </mirrors>
</settings>
EOF
}

write_odp_settings() {
    local dest="$1"
    cat > "$dest" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<settings>
  <profiles>
    <profile>
      <id>odp-staging</id>
      <repositories>
        <repository>
          <id>odp-staging-central</id>
          <url>https://repo1.acceldata.dev/repository/odp-staging-central/</url>
          <releases><enabled>true</enabled></releases>
          <snapshots><enabled>true</enabled><updatePolicy>always</updatePolicy></snapshots>
        </repository>
        <repository>
          <id>odp-staging-release</id>
          <url>https://repo1.acceldata.dev/repository/odp-staging-release/</url>
          <releases><enabled>true</enabled></releases>
          <snapshots><enabled>false</enabled></snapshots>
        </repository>
      </repositories>
      <pluginRepositories>
        <pluginRepository>
          <id>odp-staging-central</id>
          <url>https://repo1.acceldata.dev/repository/odp-staging-central/</url>
          <releases><enabled>true</enabled></releases>
          <snapshots><enabled>true</enabled><updatePolicy>always</updatePolicy></snapshots>
        </pluginRepository>
        <pluginRepository>
          <id>odp-staging-release</id>
          <url>https://repo1.acceldata.dev/repository/odp-staging-release/</url>
          <releases><enabled>true</enabled></releases>
          <snapshots><enabled>false</enabled></snapshots>
        </pluginRepository>
      </pluginRepositories>
    </profile>
  </profiles>
  <activeProfiles>
    <activeProfile>odp-staging</activeProfile>
  </activeProfiles>
</settings>
EOF
}

# A 429 or a half-written download leaves *.lastUpdated markers, and sometimes
# an HTML error page saved as a POM or a truncated JAR (Premature end of
# Content-Length). Maven then treats the bad file as present and will not
# re-fetch until those files go.
purge_repo_failures() {
    local repo="$HOME/.m2/hive-ci/$PROJECT"
    local list pom marker artifact
    case "$PROJECT" in
        hbase-*)
            # HBase uses the default ~/.m2. Only the failure markers go, so a
            # 429 on one download is retried instead of being remembered.
            if [ -d "$HOME/.m2/repository" ]; then
                while IFS= read -r -d '' marker; do
                    artifact="${marker%.lastUpdated}"
                    rm -f "$marker" "$artifact"
                done < <(find "$HOME/.m2/repository" -type f -name '*.lastUpdated' -print0 2>/dev/null || true)
            fi
            return 0
            ;;
    esac
    [ -d "$repo" ] || return 0
    # Drop the incomplete artifact beside each *.lastUpdated / *.part marker.
    # Leaving the truncated JAR is what broke Trino #236 (icu4j 72.1).
    while IFS= read -r -d '' marker; do
        artifact="${marker%.lastUpdated}"
        artifact="${artifact%.part}"
        rm -f "$marker" "$artifact"
    done < <(find "$repo" -type f \( -name '*.lastUpdated' -o -name '*.part' \) -print0 2>/dev/null || true)
    list=$(mktemp)
    find "$repo" -type f -name '*.pom' -print0 > "$list"
    while IFS= read -r -d '' pom; do
        if [ -f "$pom" ] && ! head -c 400 "$pom" | grep -q '<project'; then
            rm -rf "$(dirname "$pom")"
        fi
    done < "$list"
    rm -f "$list"
    rm -rf "$repo/com/google/inject/guice/4.1.0.3.3.6.6-SNAPSHOT"
    rm -rf "$repo/com/google/inject/extensions/guice-multibindings/4.1.0.3.3.6.6-SNAPSHOT"
    rm -rf "$repo/com/google/inject/extensions/guice-servlet/4.1.0.3.3.6.6-SNAPSHOT"
}

# Runs one Maven invocation. The subshell records Maven's status before the
# pipe, because pipefail is off so the grep filter cannot hide a real failure.
run_logged_maven() {
    local log="$1" mode="$2"
    shift 2
    printf 'mvn'
    printf ' %q' "$@"
    printf '\n'
    printf '%s\n' "mvn $*" >> "$REMOTE_ROOT/results/maven-command.txt"
    set +e
    set +o pipefail
    (
        cd "$REMOTE_ROOT/source"
        mvn "$@"
        printf '%s\n' "$?" > "$REMOTE_ROOT/results/maven-exit-code"
    ) 2>&1 | {
        if [ "$mode" = append ]; then
            tee -a "$log"
        else
            tee "$log"
        fi
    } | grep --line-buffered -E '^\[INFO\] (Building |BUILD |Reactor Summary|Total time)|^\[INFO\] .* (SUCCESS|FAILURE|SKIPPED) \[|Tests run:|^\[ERROR\]' || true
    set -e
    set -o pipefail
    if [ ! -s "$REMOTE_ROOT/results/maven-exit-code" ]; then
        printf '98\n' > "$REMOTE_ROOT/results/maven-exit-code"
    fi
}

# Maven Central answers 429 when -U rechecks every artifact, and the Acceldata
# mirror sometimes returns a truncated body (Premature end of Content-Length).
# Drop clean on a retry and resume at the module named in the log, so a long
# install is not thrown away. Only transient download failures are retried.
# mvn_rc is the caller's variable.
run_maven_phase() {
    local log="$1" mode="$2"
    shift 2
    local -a args=("$@")
    local attempt before rf arg skip_next
    local -a waits=(0 60 180 300)
    local -a next=()
    local retry_re='429|Too Many Requests|Premature end of Content-Length|Could not transfer artifact|Connection reset|Unexpected end of file from server'
    for attempt in 1 2 3 4; do
        purge_repo_failures
        if [ "$attempt" -gt 1 ]; then
            printf 'Maven hit a download/rate-limit failure. Retry %s of 4 after %s seconds.\n' "$attempt" "${waits[attempt-1]}"
            sleep "${waits[attempt-1]}"
            mode=append
        fi
        before=0
        if [ "$mode" = append ] && [ -f "$log" ]; then
            before=$(wc -c < "$log" | tr -d ' ')
        fi
        run_logged_maven "$log" "$mode" "${args[@]}"
        mvn_rc=$(cat "$REMOTE_ROOT/results/maven-exit-code")
        if [ "$mvn_rc" = "0" ]; then
            return 0
        fi
        if [ "$attempt" -eq 4 ] || ! tail -c +$((before + 1)) "$log" | grep -Eq "$retry_re"; then
            return 0
        fi
        # Drop directories for artifacts named in transfer errors (truncated jars
        # can remain without a *.lastUpdated sibling).
        purge_failed_transfer_artifacts "$log" "$before"
        next=()
        skip_next=0
        for arg in "${args[@]}"; do
            if [ "$skip_next" = 1 ]; then
                skip_next=0
                continue
            fi
            if [ "$arg" = "clean" ] || [ "$arg" = "-rf" ]; then
                [ "$arg" = "-rf" ] && skip_next=1
                continue
            fi
            next+=("$arg")
        done
        rf=$(grep -oE -- '-rf :[^[:space:]]+' "$log" | tail -n 1 || true)
        if [ -n "$rf" ]; then
            next+=("-rf" "${rf#-rf }")
            printf 'Resuming at %s\n' "${rf#-rf }"
        fi
        args=("${next[@]}")
    done
}

# Remove local-repo dirs for group:artifact:type:version mentioned after a
# truncated or failed transfer so the next attempt re-downloads a full copy.
purge_failed_transfer_artifacts() {
    local log="$1" before="$2"
    local repo="$HOME/.m2/hive-ci/$PROJECT"
    local line ga path g a v rest
    [ -d "$repo" ] || return 0
    [ -f "$log" ] || return 0
    while IFS= read -r line; do
        ga=$(printf '%s\n' "$line" | grep -oE '[a-zA-Z0-9_.-]+:[a-zA-Z0-9_.-]+:(jar|pom|war|zip):[a-zA-Z0-9._-]+' | head -n 1 || true)
        [ -n "$ga" ] || continue
        g=${ga%%:*}; rest=${ga#*:}
        a=${rest%%:*}; rest=${rest#*:}
        rest=${rest#*:}; v=$rest
        path="$repo/${g//.//}/$a/$v"
        if [ -d "$path" ]; then
            printf 'Purging truncated download %s\n' "$path"
            rm -rf "$path"
        fi
    done < <(tail -c +$((before + 1)) "$log" | grep -E 'Premature end of Content-Length|Could not transfer artifact' || true)
}

# Pinot's build script is ./mvnw -T 4 with tests on and -fn, heap -Xms512m -Xmx6g.
# Java and Maven are taken from the checked-out pom (jdk.version, maven.version),
# so the branch typed in GIT_BRANCH supplies its own toolchain. ODP Pinot still
# resolves unpublished *.3.3.6.6-SNAPSHOT artifacts as the 3.3.6.6-1011 release.
pinot_build() {
    local pom="$REMOTE_ROOT/source/pom.xml"
    local jdk mvn settings log
    jdk=$(awk -F'[<>]' '/<jdk.version>/ { gsub(/[ \t\r]/, "", $3); print $3; exit }' "$pom")
    mvn=$(awk -F'[<>]' '/<maven.version>/ { gsub(/[ \t\r]/, "", $3); print $3; exit }' "$pom")
    [ -n "$jdk" ] || jdk="${REQUIRED_JAVA_MAJOR:-17}"
    [ -n "$mvn" ] || mvn="${REQUIRED_MAVEN_VERSION:-3.9.12}"
    printf 'Pinot branch %s requests Java %s and Maven %s.\n' "${REPO_REF:-unknown}" "$jdk" "$mvn"
    REQUIRED_JAVA_MAJOR=$jdk
    REQUIRED_MAVEN_VERSION=$mvn
    export REQUIRED_JAVA_MAJOR REQUIRED_MAVEN_VERSION
    remote_bootstrap_tools
    remote_verify_tools
    log="$REMOTE_ROOT/results/maven-build.log"
    mkdir -p "$REMOTE_ROOT/results" "$HOME/.m2/hive-ci/$PROJECT"
    local -a args=(
        -T 4 -B -ntp -fn
        "-Dmaven.repo.local=$HOME/.m2/hive-ci/$PROJECT"
        -Dmaven.buildNumber.skip=true
        -DskipTests=false
        -Dmaven.test.skip=false
        -Dmaven.test.failure.ignore=true
        -DSKIP_INTEGRATION_TESTS=false
        clean install
    )
    if [ "$PROJECT" = "pinot-odp" ]; then
        settings="$REMOTE_ROOT/odp-settings.xml"
        write_odp_settings "$settings"
        args=(--settings="$settings" -Dodp.release.version=3.3.6.6-1011 "${args[@]}")
        printf 'ODP Pinot: one Maven pass, tests on, odp.release.version=3.3.6.6-1011. A test failure does not skip later modules.\n'
    else
        printf 'Apache Pinot: one Maven pass, tests on. A test failure does not skip later modules.\n'
    fi
    : > "$REMOTE_ROOT/results/maven-command.txt"
    export MAVEN_OPTS="-Xms512m -Xmx6g"
    printf 'MAVEN_OPTS=%s\n' "$MAVEN_OPTS"
    run_maven_phase "$log" truncate "${args[@]}"
    printf 'Maven exit code: %s\n' "$mvn_rc"
    if [ "$mvn_rc" != "0" ]; then
        exit "$mvn_rc"
    fi
}

# HBase: install without tests, then run the chosen profile (runSmallTests,
# runDevTests or runAllTests). The remote ~/.m2/settings.xml is never replaced:
# it carries the Maven mirror that the manual HBase build needed, so no
# private local repository is passed. ODP HBase asks for
# zookeeper 3.8.4.${odp.release.version}, an unpublished snapshot, so only the
# ODP build overrides -Dzookeeper.version.
# Failures are kept in Surefire/Allure; Maven must not abort the reactor on the
# first failing module (HBase defaults surefire.testFailureIgnore=false).
hbase_build() {
    local log="$REMOTE_ROOT/results/maven-build.log"
    local profile="${TEST_PROFILE:-}"
    local count_rc=0
    if [ -z "$profile" ]; then
        # ALL_MODULES=true runs every HBase unit/medium/large test, not only small tests.
        if [ "${ALL_MODULES:-false}" = "true" ]; then
            profile="runAllTests"
        else
            profile="runSmallTests"
        fi
    fi
    local zk="${ODP_ZOOKEEPER_VERSION:-3.8.4}"
    case "$profile" in
        runSmallTests|runDevTests|runAllTests) ;;
        *) die "TEST_PROFILE '$profile' must be runSmallTests, runDevTests, or runAllTests" ;;
    esac
    [[ "$zk" =~ ^[0-9]+(\.[0-9]+)+$ ]] || die "ODP_ZOOKEEPER_VERSION '$zk' must look like 3.8.4"
    mkdir -p "$REMOTE_ROOT/results"
    local -a common=(-B -V -ntp -Dfile.encoding=UTF-8)
    if [ "$PROJECT" = "hbase-odp" ]; then
        common+=("-Dzookeeper.version=$zk")
        printf 'ODP HBase: zookeeper.version=%s, profile %s.\n' "$zk" "$profile"
    else
        printf 'Apache HBase: profile %s.\n' "$profile"
    fi
    # Maven Central rate-limits this host's IP (HTTP 429), and every retry hit it
    # again on the first plugin download. Route central through the Acceldata
    # mirror that the ODP builds already use. The file is per run, so the host's
    # own ~/.m2/settings.xml is not changed.
    local settings="$REMOTE_ROOT/hbase-settings.xml"
    write_central_mirror_settings "$settings"
    common+=(--settings="$settings")
    printf 'Maven Central is served by https://repo1.acceldata.dev/repository/odp-central/ for this run.\n'
    : > "$REMOTE_ROOT/results/maven-command.txt"
    export MAVEN_OPTS="${MAVEN_OPTS:--Xmx2g}"
    printf 'MAVEN_OPTS=%s\n' "$MAVEN_OPTS"
    # install, not package: the module jars (including the test jars) must be in
    # ~/.m2 so that a retry after HTTP 429 can resume with -rf at one module.
    printf 'Phase 1: build and install every module without running tests.\n'
    run_maven_phase "$log" truncate "${common[@]}" -DskipTests install
    printf 'Maven install exit code: %s\n' "$mvn_rc"
    if [ "$mvn_rc" != "0" ]; then
        printf 'Maven exit code: %s\n' "$mvn_rc"
        exit "$mvn_rc"
    fi
    printf 'Phase 2: run tests with profile %s. Failures are reported by Allure, not by Maven.\n' "$profile"
    # HBase pom wires <testFailureIgnore>${surefire.testFailureIgnore}</testFailureIgnore>
    # with default false, so -Dmaven.test.failure.ignore alone does not keep the
    # reactor going after a single surefire failure. Set the HBase property too.
    run_maven_phase "$log" append "${common[@]}" \
        -DskipTests=false \
        -Dmaven.test.failure.ignore=true \
        -Dsurefire.testFailureIgnore=true \
        --fail-at-end \
        -P "$profile" \
        test
    printf 'Maven exit code: %s\n' "$mvn_rc"
    printf '%s\n' "$mvn_rc" > "$REMOTE_ROOT/results/build-exit-code"
    component_collect_reports
    component_count_tests "$REMOTE_ROOT/results/surefire-reports" || count_rc=1
    if [ "$mvn_rc" != "0" ]; then
        exit "$mvn_rc"
    fi
    if [ "$count_rc" != "0" ]; then
        printf '1\n' > "$REMOTE_ROOT/results/build-exit-code"
        printf 'No unit test case was reported. The run is not a pass.\n'
        exit 1
    fi
}

remote_build() {
    : "${REMOTE_ROOT:?}" "${FORK_COUNT:?}" "${PROJECT:?}"
    if airflow_project; then
        airflow_build
        return
    fi
    if jupyterhub_project; then
        jupyterhub_build
        return
    fi
    if clickhouse_project; then
        clickhouse_build
        return
    fi
    if ant_component_project; then
        sqoop_ant_build
        return
    fi
    if gradle_component_project; then
        gravitino_build
        return
    fi
    if kafka_project; then
        kafka_build
        return
    fi
    if yunikorn_project; then
        yunikorn_build
        return
    fi
    if maven_component_project; then
        maven_component_build
        return
    fi
    [ -f "$REMOTE_ROOT/source/pom.xml" ] || die "Source was not checked out"
    if [ "$PROJECT" = "hbase-odp" ] || [ "$PROJECT" = "hbase-upstream" ]; then
        hbase_build
        return
    fi
    if [ "$PROJECT" = "pinot-odp" ] || [ "$PROJECT" = "pinot-upstream" ]; then
        pinot_build
        return
    fi
    mkdir -p "$REMOTE_ROOT/results" "$HOME/.m2/hive-ci/$PROJECT"
    local log="$REMOTE_ROOT/results/maven-build.log"
    local mvn_rc
    # Do not pass -U. The external pins are releases, and Hive's own modules
    # come from the reactor. -U rechecks Maven Central for every artifact and
    # builds #9 and #10 died with HTTP 429 before any test ran.
    # Hive 4.1.0 does not bind surefire forkCount, so -DforkCount is unused.
    # The Maven heap stays at 2g because the test JVM already asks for 2g
    # and a 4g Maven heap next to it was killed (exit 137).
    local -a common=(
        -B -V -ntp
        "-Dmaven.repo.local=$HOME/.m2/hive-ci/$PROJECT"
        -Dtest.groups=
        "-DforkCount=$FORK_COUNT"
        "-Dtest.forkcount=$FORK_COUNT"
        "-Dsurefire.excludesFile=$REMOTE_ROOT/surefire-excludes.txt"
    )
    # MySQL, MariaDB, Postgres, Oracle, and MSSQL schema tests start Docker.
    # The test host has no docker binary. surefire.excludesFile adds these
    # patterns on top of the POM excludes.
    cat > "$REMOTE_ROOT/surefire-excludes.txt" << 'EOF'
**/dbinstall/**/*.java
**/TestSchemaToolForMetastore.java
EOF
    # Apache Hive 4.1.0 loads the Develocity Maven extension before any module
    # is read. Without the Acceldata mirror that download hits Maven Central
    # and the build exits before tests. The settings file is per run.
    if [ "$PROJECT" = "hive-upstream" ]; then
        local hive_settings="$REMOTE_ROOT/hive-settings.xml"
        write_central_mirror_settings "$hive_settings"
        common+=("--settings=$hive_settings")
        printf 'Maven Central is served by https://repo1.acceldata.dev/repository/odp-central/ for this run.\n'
    fi
    if [ "$PROJECT" = "odp-upstream-hive" ]; then
        # ODP-main requests *.3.3.6.6-SNAPSHOT. Those snapshots are not in
        # the Acceldata repositories. 3.3.6.6-1011 is the published release
        # of that line. Do not override odp.release.version: Hive's own
        # storage-api and standalone-metastore versions must stay on the
        # reactor SNAPSHOT. -Pitests is not passed: it would add 20 itests
        # modules (hive-unit, qtest*, hcatalog-unit, ...) and make the ODP
        # reactor 75 modules instead of the 55 that Apache Hive 4.1.0 builds
        # by default. Benchmark comparisons need the same 55-module set.
        local odp_build="${ODP_RELEASE_BUILD:-3.3.6.6-1011}"
        local settings="$REMOTE_ROOT/odp-settings.xml"
        write_odp_settings "$settings"
        common+=(
            "--settings=$settings"
            "-Dhadoop.version=3.3.6.${odp_build}"
            "-Dzookeeper.version=3.8.4.${odp_build}"
            "-Dtez.version=0.10.4.${odp_build}"
            "-Dhbase.version=2.6.2.${odp_build}"
            "-Dkafka.version=3.7.2.${odp_build}"
            "-Dkudu.version=1.17.0.${odp_build}"
            "-Ddruid.version=29.0.1.${odp_build}"
            -Ddruid.guice.version=4.1.0
        )
        # qtest-druid sets druid.guice.version to 4.1.0.${odp.release.version}.
        # That is not a Guice release. Upstream Hive 4.1.0 uses Guice 4.1.0.
        printf 'ODP Hive: default 55 modules, itests off. External deps pinned to %s.\n' "$odp_build"
    fi
    : > "$REMOTE_ROOT/results/maven-command.txt"
    export MAVEN_OPTS="${MAVEN_OPTS:--Xmx2g}"
    printf 'MAVEN_OPTS=%s\n' "$MAVEN_OPTS"
    if [ "$PROJECT" = "odp-upstream-hive" ]; then
        # Install every module first. A Surefire crash fails that module
        # before Maven packages it, and --fail-at-end then skips every
        # dependent, including Query Language, which is where build 6
        # recorded almost all of its 99,062 tests. After the jars are
        # installed, each module is tested with -N. One crash cannot
        # skip the remaining modules.
        local pom rel n total failed
        printf 'Installing all reactor modules without running tests.\n'
        run_maven_phase "$log" truncate "${common[@]}" -DskipTests clean install
        printf 'Maven install exit code: %s\n' "$mvn_rc"
        if [ "$mvn_rc" != "0" ]; then
            printf 'Maven exit code: %s\n' "$mvn_rc"
            exit "$mvn_rc"
        fi
        mapfile -t odp_poms < <(odp_reactor_poms "$REMOTE_ROOT/source")
        total=${#odp_poms[@]}
        printf 'Running tests in %s modules. Build 6 took about 6 hours to record 99k tests. One module cannot skip the rest.\n' "$total"
        n=0
        failed=0
        for rel in "${odp_poms[@]}"; do
            n=$((n + 1))
            if [ "$rel" = "." ]; then
                pom=pom.xml
            else
                pom="$rel/pom.xml"
            fi
            printf 'ODP module tests [%s/%s] %s\n' "$n" "$total" "$pom"
            run_maven_phase "$log" append "${common[@]}" -N -f "$pom" \
                -DskipTests=false \
                -Dmaven.test.skip=false \
                -Dmaven.test.failure.ignore=true \
                test
            if [ "$mvn_rc" != "0" ]; then
                failed=$((failed + 1))
                printf 'ODP module %s Maven exit %s. Continuing with the next module.\n' "$pom" "$mvn_rc"
            fi
        done
        printf 'ODP modules tested: %s. Modules whose Surefire crashed: %s.\n' "$total" "$failed"
        mvn_rc=0
    else
        printf 'Phase 1: install every module, including test classes, without running tests.\n'
        run_maven_phase "$log" truncate "${common[@]}" -DskipTests clean install
        printf 'Maven phase 1 exit code: %s\n' "$mvn_rc"
        if [ "$mvn_rc" != "0" ]; then
            printf 'Maven exit code: %s\n' "$mvn_rc"
            exit "$mvn_rc"
        fi
        # ql tests open hive-exec from the local repo while the ql module is
        # still in its test phase, which is before that module is installed.
        # Phase 1 puts the jars there. Phase 2 must not clean them away.
        printf 'Phase 2: run tests against the jars installed in phase 1.\n'
        run_maven_phase "$log" append "${common[@]}" \
            -DskipTests=false \
            -Dmaven.test.skip=false \
            -Dmaven.test.failure.ignore=true \
            --fail-at-end \
            install
    fi
    printf 'Maven exit code: %s\n' "$mvn_rc"
    if [ "$mvn_rc" != "0" ]; then
        exit "$mvn_rc"
    fi
}

remote_pack() {
    : "${REMOTE_ROOT:?}"
    mkdir -p "$REMOTE_ROOT/results/surefire-reports" "$REMOTE_ROOT/results/failsafe-reports"
    if [ -d "$REMOTE_ROOT/source" ]; then
        (
            cd "$REMOTE_ROOT/source"
            find . -type f -name 'TEST-*.xml' \( -path '*/surefire-reports/*' -o -path '*/failsafe-reports/*' \) | while IFS= read -r file; do
                case "$file" in
                    */surefire-reports/*)
                        dest="$REMOTE_ROOT/results/surefire-reports/${file#./}"
                        ;;
                    *)
                        dest="$REMOTE_ROOT/results/failsafe-reports/${file#./}"
                        ;;
                esac
                mkdir -p "$(dirname "$dest")"
                cp "$file" "$dest"
            done
        )
    fi
    tar -C "$REMOTE_ROOT" -czf "$REMOTE_ROOT/results.tgz" results
    printf 'Packed %s\n' "$REMOTE_ROOT/results.tgz"
}

# ---------------------------------------------------------------------------
# Apache Airflow: 2.8.3 and 3.2.2, either the Acceldata ODP fork or the Apache
# upstream tag. Each selected version gets its own virtualenv and its own
# constraints. Nothing is shared between the two versions.
#
# uv and the managed Python live under ~/hive-ci-tools, so no root access is
# needed on the target. Java and Maven are not used for Airflow. Git is still
# required because the source is cloned on the target.
# ---------------------------------------------------------------------------
UV_VERSION="${UV_VERSION:-0.13.9}"
UV_SHA256_X86_64="a7fbaff2b9a271d85c1bdb540941090fd1ce011797b4abeb48e4dcd39c2471d5"
# clang 19 for ClickHouse, from conda-forge. The official LLVM 19.1.7 x86_64 Linux
# build needs GLIBC_2.29 and GLIBCXX_3.4.26, and RHEL 8 has glibc 2.28, so it does
# not run there. conda-forge builds target an old glibc. micromamba is pinned by SHA-256.
CLANG_VERSION="19.1.7"
MICROMAMBA_VERSION="2.10.0-0"
MICROMAMBA_SHA256_X86_64="701f39c06f8e6a670a0e186c8479b9e5c0502a2f0cda6cef65d83bdd2875e8bd"
UV_SHA256_AARCH64="0797542018e541a9288855df555c8077eed06f7a47d206362030480e8ecc9f3d"

airflow_project() {
    case "${PROJECT:-}" in
        airflow-odp-2-8-3|airflow-upstream-2-8-3|airflow-odp-3-2-2|airflow-upstream-3-2-2|airflow-upstream-main) return 0 ;;
        *) return 1 ;;
    esac
}

# Sets the version, flavor, Python, and virtualenv for PROJECT.
airflow_settings() {
    case "${PROJECT:-}" in
        airflow-odp-2-8-3)      AIRFLOW_VERSION=2.8.3; AIRFLOW_FLAVOR=odp;      AIRFLOW_PY_VERSION=3.11 ;;
        airflow-upstream-2-8-3) AIRFLOW_VERSION=2.8.3; AIRFLOW_FLAVOR=upstream; AIRFLOW_PY_VERSION=3.11 ;;
        airflow-odp-3-2-2)      AIRFLOW_VERSION=3.2.2; AIRFLOW_FLAVOR=odp;      AIRFLOW_PY_VERSION=3.12 ;;
        airflow-upstream-3-2-2) AIRFLOW_VERSION=3.2.2; AIRFLOW_FLAVOR=upstream; AIRFLOW_PY_VERSION=3.12 ;;
        # main tracks the default branch; its constraints live on the constraints-main branch.
        airflow-upstream-main)  AIRFLOW_VERSION=main; AIRFLOW_FLAVOR=upstream; AIRFLOW_PY_VERSION=3.12 ;;
        *) die "PROJECT '${PROJECT:-}' is not an Airflow project" ;;
    esac
    AIRFLOW_VENV="${REMOTE_ROOT:?}/venv-airflow-${AIRFLOW_VERSION}-${AIRFLOW_FLAVOR}"
}

# OS packages the ODP requirements need to compile python-ldap, gssapi (Kerberos)
# and the XML/ODBC bindings. Same list as odp/install_prereqs.sh, plus the
# compiler and SASL, OpenSSL, and libffi headers that script assumes are present.
# Missing packages are installed with `sudo -n` when the SSH user has it. Without
# it the stage fails here with the exact list, instead of later inside a compile.
airflow_prereqs() {
    local id id_like family required optional p
    local missing="" missing_optional="" pm
    id=$(sed -n 's/^ID=//p' /etc/os-release | head -n 1 | tr -d '"')
    id_like=$(sed -n 's/^ID_LIKE=//p' /etc/os-release | head -n 1 | tr -d '"')
    case " $id $id_like " in
        *" rhel "*|*" centos "*|*" fedora "*|*" rocky "*|*" almalinux "*) family=rpm ;;
        *" debian "*|*" ubuntu "*) family=deb ;;
        *) die "No OS package list for '$id'. Install a C compiler and the LDAP, Kerberos, and SASL development headers." ;;
    esac
    if [ "$family" = "rpm" ]; then
        required="gcc gcc-c++ make krb5-devel openldap-devel cyrus-sasl-devel openssl-devel libffi-devel"
        optional="libxml2-devel xmlsec1 xmlsec1-devel xmlsec1-openssl-devel libtool-ltdl-devel unixODBC unixODBC-devel"
    else
        required="build-essential pkg-config libkrb5-dev krb5-config libldap2-dev libsasl2-dev libssl-dev libffi-dev"
        optional="libxml2-dev xmlsec1 libxmlsec1-dev libxmlsec1-openssl libltdl-dev unixodbc unixodbc-dev"
    fi

    airflow_pkg_installed() {
        if [ "$family" = "rpm" ]; then rpm -q "$1" >/dev/null 2>&1; else dpkg -s "$1" >/dev/null 2>&1; fi
    }
    for p in $required; do
        airflow_pkg_installed "$p" || missing="$missing $p"
    done
    for p in $optional; do
        airflow_pkg_installed "$p" || missing_optional="$missing_optional $p"
    done
    missing="${missing# }"
    missing_optional="${missing_optional# }"
    if [ -z "$missing$missing_optional" ]; then
        printf 'OS packages for the ODP Airflow build are installed.\n'
        return 0
    fi
    printf 'Missing required OS packages: %s\n' "${missing:-none}"
    printf 'Missing optional OS packages: %s\n' "${missing_optional:-none}"

    if command -v sudo >/dev/null 2>&1 && sudo -n true >/dev/null 2>&1; then
        if [ "$family" = "rpm" ]; then
            if command -v dnf >/dev/null 2>&1; then pm=dnf; else pm=yum; fi
            [ -z "$missing" ] || sudo -n "$pm" install -y $missing || true
            for p in $missing_optional; do
                sudo -n "$pm" install -y "$p" || printf 'WARNING: optional package %s could not be installed\n' "$p"
            done
        else
            sudo -n env DEBIAN_FRONTEND=noninteractive apt-get update || true
            [ -z "$missing" ] || sudo -n env DEBIAN_FRONTEND=noninteractive apt-get install -y $missing || true
            for p in $missing_optional; do
                sudo -n env DEBIAN_FRONTEND=noninteractive apt-get install -y "$p" || printf 'WARNING: optional package %s could not be installed\n' "$p"
            done
        fi
        missing=""
        for p in $required; do
            airflow_pkg_installed "$p" || missing="$missing $p"
        done
        missing="${missing# }"
        [ -z "$missing" ] || die "These required OS packages are still missing after the install attempt: $missing"
        printf 'Required OS packages are installed.\n'
    elif [ -n "$missing" ]; then
        if [ "$family" = "rpm" ]; then
            die "Required OS packages are missing and ${USER:-the SSH user} has no passwordless sudo: $missing. As root run: dnf install -y $missing"
        else
            die "Required OS packages are missing and ${USER:-the SSH user} has no passwordless sudo: $missing. As root run: apt-get install -y $missing"
        fi
    else
        printf 'WARNING: optional OS packages are missing and sudo is not available: %s\n' "$missing_optional"
    fi
}

airflow_bootstrap_tools() {
    airflow_settings
    local tools="$HOME/hive-ci-tools"
    local env_file="${REMOTE_ROOT:?}/tools-env.sh"
    local uv_dir="$tools/uv-${UV_VERSION}"
    local uv_bin="$uv_dir/uv"
    mkdir -p "$tools" "$REMOTE_ROOT/results"
    exec 9>"$tools/.bootstrap.lock"
    if command -v flock >/dev/null 2>&1; then
        flock 9
    fi

    command -v curl >/dev/null 2>&1 || die "curl is required on the target to download uv and Python"
    command -v tar >/dev/null 2>&1 || die "tar is required on the target"

    if command -v git >/dev/null 2>&1; then
        printf 'Git already on PATH: %s\n' "$(git --version)"
    else
        printf 'Git is not installed. Trying the OS package, then a user-level Git under %s\n' "$tools"
        if ! try_package_git; then
            install_user_git "$tools"
        fi
        hash -r
    fi
    command -v git >/dev/null 2>&1 || die "git is still not on PATH"
    local git_bin
    git_bin=$(dirname "$(abs_bin git)")

    if [ "$AIRFLOW_FLAVOR" = "odp" ]; then
        airflow_prereqs
    fi

    if [ ! -x "$uv_bin" ]; then
        local arch triple expected archive actual
        arch=$(uname -m)
        case "$arch" in
            x86_64) triple=x86_64-unknown-linux-gnu; expected=$UV_SHA256_X86_64 ;;
            aarch64) triple=aarch64-unknown-linux-gnu; expected=$UV_SHA256_AARCH64 ;;
            *) die "No uv build for architecture $arch" ;;
        esac
        printf 'Installing uv %s under %s\n' "$UV_VERSION" "$uv_dir"
        mkdir -p "$uv_dir"
        archive="$uv_dir/uv.tar.gz"
        curl -fsSL --retry 5 --retry-delay 10 --retry-connrefused -o "$archive" \
            "https://github.com/astral-sh/uv/releases/download/${UV_VERSION}/uv-${triple}.tar.gz" \
            || die "Could not download uv ${UV_VERSION} from github.com. Allow outbound HTTPS to github.com."
        actual=$(file_sha256 "$archive")
        [ "$actual" = "$expected" ] || die "uv archive checksum mismatch; refusing to install"
        tar -xzf "$archive" -C "$uv_dir" --strip-components=1
        rm -f "$archive"
        chmod 755 "$uv_bin"
    fi
    printf 'uv: %s\n' "$("$uv_bin" --version)"

    export UV_CACHE_DIR="$tools/uv-cache"
    export UV_PYTHON_INSTALL_DIR="$tools/uv-python"
    if ! "$uv_bin" python find "$AIRFLOW_PY_VERSION" >/dev/null 2>&1; then
        printf 'Python %s not found. Installing a managed build under %s\n' "$AIRFLOW_PY_VERSION" "$UV_PYTHON_INSTALL_DIR"
        airflow_net_retry "$uv_bin" python install "$AIRFLOW_PY_VERSION" \
            || die "Could not install Python $AIRFLOW_PY_VERSION with uv. Allow outbound HTTPS to github.com, or install Python $AIRFLOW_PY_VERSION system-wide."
    fi

    if command -v flock >/dev/null 2>&1; then
        flock -u 9
    fi
    exec 9>&-
    umask 077
    {
        printf 'export UV_CACHE_DIR=%q\n' "$UV_CACHE_DIR"
        printf 'export UV_PYTHON_INSTALL_DIR=%q\n' "$UV_PYTHON_INSTALL_DIR"
        printf 'export PATH=%q:%q:"$PATH"\n' "$uv_dir" "$git_bin"
    } > "$env_file"
    printf 'Tool bootstrap finished (uv, Python %s, Git). Environment file: %s\n' "$AIRFLOW_PY_VERSION" "$env_file"
}

airflow_verify_tools() {
    airflow_settings
    local out="$REMOTE_ROOT/results/environment.properties"
    mkdir -p "$REMOTE_ROOT/results"
    {
        printf 'hostname=%s\n' "$(hostname)"
        printf 'cluster_ip=%s\n' "$CLUSTER_IP"
        printf 'os=%s\n' "$OS"
        printf 'project=%s\n' "$PROJECT"
    } > "$out"
    command -v uv >/dev/null 2>&1 || die "uv is not on PATH for ${USER:-the SSH user}. The tools stage did not finish."
    local uv_version py_bin py_version
    uv_version=$(uv --version | awk '{print $2}')
    py_bin=$(uv python find "$AIRFLOW_PY_VERSION") || die "Python $AIRFLOW_PY_VERSION is not available to uv"
    py_version=$("$py_bin" --version 2>&1 | awk '{print $2}')
    case "$py_version" in
        "$AIRFLOW_PY_VERSION".*) ;;
        *) die "Python $AIRFLOW_PY_VERSION is required. uv found $py_version at $py_bin" ;;
    esac
    command -v git >/dev/null 2>&1 || die "git is not installed on the target"
    {
        printf 'uv_version=%s\n' "$uv_version"
        printf 'python_bin=%s\n' "$py_bin"
        printf 'python_version=%s\n' "$py_version"
        printf 'git_version=%s\n' "$(git --version | awk '{print $3}')"
    } >> "$out"
    printf 'Tools accepted: uv %s, Python %s, Git\n' "$uv_version" "$py_version"
}

# Writes the constraints file used by this run to $1.
# ODP: the ODP constraints in the checked-out source, with the same pin removals
# that odp/buildtarball*.sh apply. Upstream: the Apache constraints file for the tag.
airflow_constraints() {
    local dest="$1" src="$2"
    if [ "$AIRFLOW_FLAVOR" = "odp" ]; then
        local file="$src/odp/constraints-${AIRFLOW_PY_VERSION}.txt"
        local deny
        [ -s "$file" ] || die "ODP constraints file is missing from the source: odp/constraints-${AIRFLOW_PY_VERSION}.txt"
        if [ "$AIRFLOW_VERSION" = "2.8.3" ]; then
            deny='^(mysqlclient|aiofiles|cachetools|distlib|filelock|google-auth|kubernetes|kubernetes-asyncio|platformdirs|requests-oauthlib|websocket-client|apache-airflow-providers-cncf-kubernetes|openlineage-python|openlineage-integration-common|openlineage[-_]sql|apache-airflow-providers-openlineage|apache-airflow-providers-common-sql|apache-airflow-providers-common-compat|sqlparse|google-re2)'
        else
            deny='^(mysqlclient|aiofiles|cachetools|distlib|filelock|google-auth|kubernetes|kubernetes-asyncio|platformdirs|requests-oauthlib|websocket-client|apache-airflow-providers-cncf-kubernetes|google-re2)'
        fi
        grep -v -E "$deny" "$file" > "$dest" || true
        airflow_say "Constraints: odp/constraints-${AIRFLOW_PY_VERSION}.txt with the ODP pin removals applied"
    else
        curl -fsSL --retry 5 --retry-delay 10 --retry-connrefused -o "$dest" \
            "https://raw.githubusercontent.com/apache/airflow/constraints-${AIRFLOW_VERSION}/constraints-${AIRFLOW_PY_VERSION}.txt" \
            || die "Could not download the Apache constraints for Airflow ${AIRFLOW_VERSION} on Python ${AIRFLOW_PY_VERSION}"
        airflow_say "Constraints: Apache constraints-${AIRFLOW_VERSION} constraints-${AIRFLOW_PY_VERSION}.txt"
    fi
    [ -s "$dest" ] || die "The constraints file is empty"
}

# Tests that cannot pass against the pinned dependencies because of a bug in the
# test itself. Each is deselected, listed in results/known-failures.txt, and
# reported as a skipped test in JUnit and Allure. Format: "<pytest id>|<reason>".
AIRFLOW_KNOWN_BROKEN_TESTS=(
    "odp-airflow-ranger-auth-manager/tests/test_ranger_auth_manager.py::test_list_filtering_asks_ranger_instead_of_fab|The test calls FabAuthManager.get_authorized_dag_ids with a stub _User that has no perms attribute. apache-airflow-providers-fab 3.6.4 (the ODP pin) reads user.perms, so the call raises AttributeError. Fix the stub in the ODP repo (give _User a perms attribute that grants read on every resource)."
)

# Writes the deselected known-broken tests as skipped JUnit test cases to $1.
airflow_known_broken_junit() {
    local dest="$1" entry test_id reason count=0 body=""
    for entry in "${AIRFLOW_KNOWN_BROKEN_TESTS[@]}"; do
        test_id="${entry%%|*}"
        reason="${entry#*|}"
        grep -q "def ${test_id##*::}(" "$REMOTE_ROOT/source/${test_id%%::*}" 2>/dev/null || continue
        reason=$(printf '%s' "$reason" | sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g' -e 's/"/\&quot;/g')
        body="${body}  <testcase classname=\"${test_id%%::*}\" name=\"${test_id##*::}\" time=\"0\"><skipped message=\"Not run: known broken test. ${reason}\"/></testcase>
"
        count=$((count + 1))
    done
    [ "$count" -gt 0 ] || return 0
    {
        printf '<?xml version="1.0" encoding="utf-8"?>\n'
        printf '<testsuite name="known-broken-not-run" tests="%s" skipped="%s" failures="0" errors="0">\n' "$count" "$count"
        printf '%s' "$body"
        printf '</testsuite>\n'
    } > "$dest"
}

airflow_say() {
    printf '%s\n' "$*" | tee -a "${AIRFLOW_LOG:-/dev/null}"
}

# Runs a download command, retrying only when the output shows a network error
# (connection reset, timeout, DNS). Resolution and build errors fail at once.
airflow_net_retry() {
    local net_re='error sending request|Connection reset|connection closed|timed out|operation timed out|client error \(Connect\)|dns error|Temporary failure in name resolution|Failed to download|Network is unreachable|HTTP status server error|50[234] '
    local out attempt rc max=4
    out=$(mktemp)
    for attempt in $(seq 1 "$max"); do
        set +e
        "$@" 2>&1 | tee "$out" | tee -a "${AIRFLOW_LOG:-/dev/null}"
        rc=${PIPESTATUS[0]}
        set -e
        if [ "$rc" = "0" ]; then
            rm -f "$out"
            return 0
        fi
        if [ "$attempt" = "$max" ] || ! grep -q -E "$net_re" "$out"; then
            rm -f "$out"
            return "$rc"
        fi
        airflow_say "Network error during download (attempt $attempt of $max). Retrying in $((attempt * 30))s."
        sleep $((attempt * 30))
    done
}

airflow_build() {
    airflow_settings
    : "${REMOTE_ROOT:?}"
    local src="$REMOTE_ROOT/source"
    local results="$REMOTE_ROOT/results"
    local py="$AIRFLOW_VENV/bin/python"
    local constraints="$results/constraints-used.txt"
    local paths="${AIRFLOW_TEST_PATHS:-}"
    local init found uv_bin
    local rc=0 ranger_rc=0 final_rc=0
    local skip_db=1
    local -a path_args=()
    local -a cov=()
    local -a pytest_extra=()

    mkdir -p "$results/pytest-reports" "$REMOTE_ROOT/airflow-home"
    AIRFLOW_LOG="$results/airflow-build.log"
    export AIRFLOW_LOG
    # Written first, so a failure before pytest is reported as a failed build.
    printf '1\n' > "$results/build-exit-code"
    : > "$AIRFLOW_LOG"
    uv_bin=$(command -v uv) || die "uv is not on PATH. The tools stage did not finish."
    [ -f "$src/pyproject.toml" ] || [ -f "$src/airflow-core/pyproject.toml" ] || die "Source was not checked out"

    if [ "$AIRFLOW_VERSION" = "2.8.3" ]; then
        init="$src/airflow/__init__.py"
    else
        init="$src/airflow-core/src/airflow/__init__.py"
    fi
    [ -f "$init" ] || die "Airflow version file not found in the checkout: ${init#"$src"/}"
    found=$(awk -F'"' '/^__version__ *=/ {print $2; exit}' "$init")
    case "$found" in
        "$AIRFLOW_VERSION"|"$AIRFLOW_VERSION".*|"$AIRFLOW_VERSION"+*) ;;
        *) [ "$AIRFLOW_VERSION" = "main" ] || die "The checkout reports Airflow '$found', not $AIRFLOW_VERSION. Check the branch." ;;
    esac
    airflow_say "Airflow ${AIRFLOW_VERSION} (${AIRFLOW_FLAVOR}) on Python ${AIRFLOW_PY_VERSION}. Source reports version ${found}."

    if [ -z "$paths" ]; then
        if [ "${ALL_MODULES:-false}" = "true" ]; then
            # Full unit suite, matching ODP TESTS=<comp>:all (not system/provider/integration).
            if [ "$AIRFLOW_VERSION" = "2.8.3" ]; then
                paths="tests"
            else
                paths="airflow-core/tests"
            fi
            skip_db=0
            pytest_extra+=(--continue-on-collection-errors)
            [ -d "$src/tests/system" ] && pytest_extra+=(--ignore=tests/system)
            [ -d "$src/tests/providers" ] && pytest_extra+=(--ignore=tests/providers)
            [ -d "$src/tests/integration" ] && pytest_extra+=(--ignore=tests/integration)
        elif [ "$AIRFLOW_VERSION" = "2.8.3" ]; then
            paths="tests/utils tests/serialization"
        else
            paths="airflow-core/tests/unit/utils airflow-core/tests/unit/serialization"
        fi
    fi
    read -r -a path_args <<< "$paths"
    local p
    for p in "${path_args[@]}"; do
        [ -e "$src/$p" ] || die "Test path not found in the checkout: $p"
    done
    airflow_say "Unit test paths: ${path_args[*]}"

    airflow_constraints "$constraints" "$src"
    if [ "$AIRFLOW_FLAVOR" = "odp" ]; then
        cp "$src/odp/requirements.txt" "$results/odp-requirements.txt"
    fi

    export UV_HTTP_TIMEOUT="${UV_HTTP_TIMEOUT:-180}"
    export UV_HTTP_RETRIES="${UV_HTTP_RETRIES:-8}"
    export UV_CONCURRENT_DOWNLOADS="${UV_CONCURRENT_DOWNLOADS:-8}"

    airflow_say "Creating virtualenv $AIRFLOW_VENV"
    rm -rf "$AIRFLOW_VENV"
    airflow_net_retry "$uv_bin" venv --python "$AIRFLOW_PY_VERSION" "$AIRFLOW_VENV"

    local -a pip=(airflow_net_retry "$uv_bin" pip install --python "$py" -c "$constraints")
    if [ "$AIRFLOW_FLAVOR" = "odp" ]; then
        # Same as odp/buildtarball*.sh: C99 mode for gssapi and krb5.
        export CFLAGS="-std=gnu99" CXXFLAGS="-std=gnu99"
    fi
    if [ "$AIRFLOW_FLAVOR" = "odp" ] && [ "$AIRFLOW_VERSION" = "2.8.3" ]; then
        # odp/constraints-3.11.txt contradicts itself (for example cryptography
        # 48.0.1 needs cffi>=2 but cffi is pinned to 1.16.0; botocore 1.33.13
        # needs urllib3<2.1 but urllib3 is pinned to 2.7.0), so no environment
        # can satisfy every pin. odp/requirements.txt alone does resolve. It is
        # resolved with the constraints as soft preferences (uv keeps a pin
        # wherever it is compatible), and every pin that had to move is written
        # to results/constraint-overrides.txt. Nothing is skipped silently.
        local resolved="$results/odp-resolved-requirements.txt"
        cp "$constraints" "$resolved"
        airflow_say "ODP 2.8.3: resolving odp/requirements.txt with the ODP constraints as preferences (the constraints alone are inconsistent)"
        airflow_net_retry "$uv_bin" pip compile --python "$py" --no-header --no-annotate \
            "$src/odp/requirements.txt" -o "$resolved"
        "$py" -c '
import re, sys
def load(path):
    pins = {}
    for line in open(path):
        m = re.match(r"^([A-Za-z0-9_.-]+)==([^\s;]+)", line)
        if m:
            pins[re.sub(r"[-_.]+", "-", m.group(1)).lower()] = m.group(2)
    return pins
want, got = load(sys.argv[1]), load(sys.argv[2])
moved = sorted(k for k in want if k in got and want[k] != got[k])
print("# ODP constraint pins that had to change so that odp/requirements.txt resolves (pin -> installed):")
for k in moved:
    print("%s %s -> %s" % (k, want[k], got[k]))
' "$constraints" "$resolved" > "$results/constraint-overrides.txt"
        airflow_say "Constraint pins changed to make the ODP requirements resolve:"
        sed 1d "$results/constraint-overrides.txt" | tee -a "$AIRFLOW_LOG"
        airflow_say "Installing the resolved ODP requirements"
        airflow_net_retry "$uv_bin" pip install --python "$py" -r "$resolved"
        # The source install below is held to exactly what was just installed.
        grep -E '^[A-Za-z]' "$resolved" | grep -v -i -E '^apache-airflow==' > "$results/constraints-step2.txt" || true
        pip=(airflow_net_retry "$uv_bin" pip install --python "$py" -c "$results/constraints-step2.txt")
    elif [ "$AIRFLOW_FLAVOR" = "odp" ]; then
        airflow_say "Installing ODP requirements (odp/requirements.txt)"
        "${pip[@]}" -r "$src/odp/requirements.txt"
    fi
    if [ "$AIRFLOW_VERSION" = "2.8.3" ]; then
        # devel-tests alone lacks kubernetes, numpy, deltalake, and the Google
        # provider that tests/utils and tests/serialization import. ODP already
        # installs kubernetes and the Google provider from its requirements.
        local extras="devel-tests" extra_pkgs=(numpy deltalake)
        if [ "$AIRFLOW_FLAVOR" = "upstream" ]; then
            # tests/ imports airflow.providers.celery, which is not in devel-tests.
            extras="devel-tests,google,cncf.kubernetes,celery"
        fi
        airflow_say "Installing the Airflow 2.8.3 source tree (editable) with extras [${extras}] and ${extra_pkgs[*]}"
        "${pip[@]}" -e "${src}[${extras}]" "${extra_pkgs[@]}"
    else
        # Airflow 3.2.2 is a uv workspace. Core, task-sdk, devel-common, and the
        # shared/* packages are installed from the checkout, so their pins are
        # left out of this one step (written to results/constraint-overrides.txt).
        # --no-sources stops uv from also swapping the released providers for the
        # older in-tree copies; the providers stay at the pinned released versions.
        local source_pins='^(apache-airflow|apache-airflow-core|apache-airflow-task-sdk|apache-airflow-devel-common|apache-airflow-mypy|apache-airflow-shared-[a-z-]+)=='
        local ed_constraints="$results/constraints-editable.txt"
        grep -v -E "$source_pins" "$constraints" > "$ed_constraints" || true
        {
            printf '# Pins left out of the editable source install of Airflow %s (installed from the checkout instead):\n' "$AIRFLOW_VERSION"
            grep -E "$source_pins" "$constraints" || true
        } > "$results/constraint-overrides.txt"
        local -a ed=(-e "$src/airflow-core" -e "$src/task-sdk" -e "$src/devel-common[basic]")
        if [ "$AIRFLOW_VERSION" = "main" ]; then
            # Serialization tests import airflow.providers.cncf.kubernetes.pod_generator.
            ed=(-e "$src" "${ed[@]}" -e "$src/providers/cncf/kubernetes")
        fi
        local shared_dir
        for shared_dir in "$src"/shared/*/; do
            ed+=(-e "${shared_dir%/}")
        done
        airflow_say "Constraint override: the source packages' pins are left out of the editable step (results/constraint-overrides.txt)"
        airflow_say "Installing the Airflow 3.2.2 workspace from source (editable): core, task-sdk, devel-common, and shared/*. Providers stay at the pinned released versions."
        airflow_net_retry "$uv_bin" pip install --python "$py" --no-sources -c "$ed_constraints" "${ed[@]}"
    fi
    if [ "$AIRFLOW_FLAVOR" = "odp" ] && [ "$AIRFLOW_VERSION" = "3.2.2" ]; then
        # --no-deps: the package declares apache-airflow, which must not be re-resolved.
        airflow_say "Installing the Ranger authorization manager (--no-deps)"
        airflow_net_retry "$uv_bin" pip install --python "$py" --no-deps "$src/odp-airflow-ranger-auth-manager"
    fi

    # Installation is not success. Check the resolved set and the real import.
    airflow_say "Dependency check (uv pip check)"
    if ! "$uv_bin" pip check --python "$py" 2>&1 | tee "$results/pip-check.txt"; then
        airflow_say "pip check reported broken requirements. The build is marked failed."
        final_rc=1
    fi
    "$uv_bin" pip freeze --python "$py" > "$results/installed-packages.txt"
    "$uv_bin" pip list --python "$py" > "$results/pip-list.txt"

    local imported
    imported=$("$py" -c 'import airflow; print(airflow.__version__)' 2>&1) || die "import airflow failed: $imported"
    case "$imported" in
        "$AIRFLOW_VERSION"|"$AIRFLOW_VERSION".*|"$AIRFLOW_VERSION"+*) ;;
        *) [ "$AIRFLOW_VERSION" = "main" ] || die "The venv imports airflow $imported, not $AIRFLOW_VERSION" ;;
    esac
    airflow_say "Import check: airflow $imported in $AIRFLOW_VENV"

    if "$py" -c 'import pytest_cov' >/dev/null 2>&1; then
        cov=(--cov=airflow "--cov-report=xml:$results/coverage.xml")
    fi

    export AIRFLOW_HOME="$REMOTE_ROOT/airflow-home"
    export AIRFLOW__CORE__LOAD_EXAMPLES=False
    # Airflow's own CI runs in UTC. time_machine.travel("YYYY-MM-DD") uses local
    # time, so date-based tests fail on hosts east of UTC without this.
    export TZ=UTC
    local xml_name="TEST-airflow-${AIRFLOW_VERSION}-${AIRFLOW_FLAVOR}-unit.xml"
    local -a pytest_flags=(-p no:cacheprovider -q)
    if [ "$skip_db" = "1" ]; then
        pytest_flags=(--skip-db-tests "${pytest_flags[@]}")
        airflow_say "Unit tests: pytest ${path_args[*]} --skip-db-tests (serial; DB-marked tests are skipped)"
    else
        airflow_say "Unit tests: pytest ${path_args[*]} ${pytest_extra[*]} (full unit suite; DB-marked tests included)"
    fi
    pytest_flags+=("${pytest_extra[@]+"${pytest_extra[@]}"}")
    set +e
    (
        cd "$src" && "$py" -m pytest "${path_args[@]}" "${pytest_flags[@]}" \
            --junitxml="$results/pytest-reports/$xml_name" "${cov[@]}"
    ) 2>&1 | tee -a "$AIRFLOW_LOG"
    rc=${PIPESTATUS[0]}
    set -e

    if [ "$AIRFLOW_FLAVOR" = "odp" ] && [ "$AIRFLOW_VERSION" = "3.2.2" ] && [ -d "$src/odp-airflow-ranger-auth-manager/tests" ]; then
        # Some Ranger tests call the real FAB code, which reads the dag table.
        airflow_say "Initializing the Airflow metadata DB (SQLite under $AIRFLOW_HOME) for the Ranger tests"
        set +e
        "$AIRFLOW_VENV/bin/airflow" db migrate 2>&1 | tee -a "$AIRFLOW_LOG"
        ranger_rc=${PIPESTATUS[0]}
        set -e
        if [ "$ranger_rc" != "0" ]; then
            airflow_say "airflow db migrate failed (exit $ranger_rc). The Ranger tests are not run and the build is marked failed."
        else
            local -a ranger_deselect=()
            local entry test_id reason
            : > "$results/known-failures.txt"
            for entry in "${AIRFLOW_KNOWN_BROKEN_TESTS[@]}"; do
                test_id="${entry%%|*}"
                reason="${entry#*|}"
                grep -q "def ${test_id##*::}(" "$src/${test_id%%::*}" 2>/dev/null || continue
                ranger_deselect+=(--deselect "${test_id#odp-airflow-ranger-auth-manager/}")
                printf '%s\n    %s\n' "$test_id" "$reason" >> "$results/known-failures.txt"
                airflow_say "NOT RUN (known broken in the ODP source): $test_id"
                airflow_say "    $reason"
            done
            airflow_known_broken_junit "$results/pytest-reports/TEST-airflow-3.2.2-odp-not-run.xml"
            airflow_say "Ranger authorization manager tests (odp-airflow-ranger-auth-manager/tests)"
            set +e
            (
                cd "$src/odp-airflow-ranger-auth-manager" && "$py" -m pytest tests -p no:cacheprovider -q \
                    "${ranger_deselect[@]}" \
                    --junitxml="$results/pytest-reports/TEST-airflow-3.2.2-odp-ranger-auth.xml"
            ) 2>&1 | tee -a "$AIRFLOW_LOG"
            ranger_rc=${PIPESTATUS[0]}
            set -e
        fi
    fi

    [ "$rc" = "0" ] || final_rc=$rc
    if [ "$final_rc" = "0" ] && [ "$ranger_rc" != "0" ]; then
        final_rc=$ranger_rc
    fi
    cat > "$results/not-run.txt" << EOF
Not run by this pipeline: integration, system, and external-service tests
(marked integration, system, backend, or quarantined; they need live services).
$(if [ "$skip_db" = "1" ]; then printf '%s\n' 'Database-marked unit tests are skipped by --skip-db-tests.'; else printf '%s\n' 'ALL_MODULES=true: full unit suite, including database-marked tests.'; fi)
Unit paths: ${path_args[*]}
EOF
    if [ -s "$results/known-failures.txt" ]; then
        {
            printf '\nDeselected because the test itself is broken against the pinned dependencies:\n'
            cat "$results/known-failures.txt"
        } >> "$results/not-run.txt"
    fi
    printf '%s\n' "$final_rc" > "$results/build-exit-code"
    airflow_say "Airflow test exit code: $final_rc (unit pytest $rc, ranger $ranger_rc)"
    if [ "$final_rc" != "0" ]; then
        exit "$final_rc"
    fi
}

# ---------------------------------------------------------------------------
# Upstream components: Apache Celeborn, Apache Flink, Apache Gravitino,
# JupyterHub, and ClickHouse. Each PROJECT is an upstream release tag. No ODP
# fork is involved, and GIT_BRANCH does not change the tag.
#   Celeborn, Flink (Maven)      JDK and Maven from the Jenkinsfile (remote_bootstrap_tools)
#   Gravitino (Gradle)           JDK 17 from the Jenkinsfile; Gradle comes from the wrapper
#   JupyterHub (Python, Node)    uv, Python 3.12, and Node.js 24 under ~/hive-ci-tools
#   ClickHouse (CMake, C++)      clang 19+, cmake, ninja must already be on the SSH PATH
# COMPONENT_TEST_MODULES selects what runs, and its meaning depends on the build
# system: Maven modules, Gradle task paths, pytest paths, or gtest filters.
# An empty value runs the default for the component.
# ---------------------------------------------------------------------------
NODE_VERSION="v24.22.3"
NODE_SHA256_X86_64="4f2b175a6d53a5c617a80dba2676238a0688cef28c6da4eba35c7d844e66fcfb"
NODE_SHA256_AARCH64="6e51a2ada00f0011cc266f65d98922b403d7ad88f809ca2aa615a5fe1ce6e86c"
COMPONENT_TOKENS=()

maven_component_project() {
    case "${PROJECT:-}" in
        celeborn-upstream-*|flink-upstream-*|zookeeper-upstream-*) return 0 ;;
        nifi-upstream-*|ranger-upstream-*|seatunnel-upstream-*) return 0 ;;
        spark-upstream-*|spark-rapids-upstream-*|trino-upstream-*|trino-gateway-upstream-*) return 0 ;;
        ambari-upstream-*|druid-upstream-*|hadoop-upstream-*|knox-upstream-*|livy-upstream-*) return 0 ;;
        oozie-upstream-*|ozone-upstream-*|phoenix-upstream-*|tez-upstream-*|zeppelin-upstream-*) return 0 ;;
        trino-hadoop-apache-upstream-*|trino-hive-apache-upstream-*|trino-hive-jdbc-upstream-*|polaris-upstream-*|bigtop-upstream-*) return 0 ;;
        main-*) return 0 ;;
        *) return 1 ;;
    esac
}

gradle_component_project() {
    case "${PROJECT:-}" in
        gravitino-upstream-1-3-0|registry-upstream-1-0-0-rc2) return 0 ;;
        kafka-upstream-3-7-2|kafka-upstream-4-3-0) return 0 ;;
        # sqoop-upstream-1-4-7 is Ant (release-1.4.7-rc0 has build.xml, no gradlew).
        cruise-control-upstream-2-5-84|cruise-control-upstream-2-5-137|solr-upstream-8-11-3) return 0 ;;
        main-kafka|main-kafka3|main-cruise-control|main-cruise-control3|main-solr|main-sqoop) return 0 ;;
        *) return 1 ;;
    esac
}

ant_component_project() {
    case "${PROJECT:-}" in
        sqoop-upstream-1-4-7) return 0 ;;
        *) return 1 ;;
    esac
}

kafka_project() {
    [ "${PROJECT:-}" = "kafka-upstream-2-8-2" ]
}

jupyterhub_project() {
    case "${PROJECT:-}" in
        jupyterhub-upstream-5-2-1|jupyterhub-upstream-5-5-0) return 0 ;;
        *) return 1 ;;
    esac
}

clickhouse_project() {
    [ "${PROJECT:-}" = "clickhouse-upstream-25-5-4-38" ]
}

yunikorn_project() {
    [ "${PROJECT:-}" = "yunikorn-upstream-1-10-0" ]
}

# jupyterhub-upstream-5-5-0 -> 5.5.0
jupyterhub_version() {
    printf '%s' "${PROJECT#jupyterhub-upstream-}" | tr '-' '.'
}

# Splits COMPONENT_TEST_MODULES on spaces and commas into COMPONENT_TOKENS.
component_tokens() {
    local raw="${COMPONENT_TEST_MODULES:-}"
    raw="${raw//,/ }"
    COMPONENT_TOKENS=()
    if [ -n "$raw" ]; then
        read -r -a COMPONENT_TOKENS <<< "$raw"
    fi
}

# Copies the JUnit XML that Maven (Surefire and Scalatest) and Gradle wrote under
# the checkout into results/surefire-reports, keeping the module path.
component_collect_reports() {
    local src="$REMOTE_ROOT/source" dest="$REMOTE_ROOT/results/surefire-reports"
    local file rel
    mkdir -p "$dest"
    [ -d "$src" ] || return 0
    while IFS= read -r file; do
        rel="${file#"$src"/}"
        mkdir -p "$dest/$(dirname "$rel")"
        cp "$file" "$dest/$rel"
    done < <(find "$src" -type f -name 'TEST-*.xml' \( -path '*/target/surefire-reports/*' -o -path '*/target/test-reports/*' -o -path '*/build/test-results/*' -o -path '*/build/test/*' \))
}

# Succeeds only when the reports in $1 contain at least one test case. A tool
# that exits 0 without running a test is not a pass.
component_count_tests() {
    local dir="$1" count
    count=$(find "$dir" -type f -name 'TEST-*.xml' -exec cat {} + 2>/dev/null | grep -o '<testcase' | wc -l | tr -d ' ' || true)
    count="${count:-0}"
    printf 'Test cases in reports under %s: %s\n' "$dir" "$count"
    [ "$count" -gt 0 ]
}

# Maven components. Phase 1 installs without tests. Phase 2 runs the tests.
# With a module selection, Phase 1 also builds the modules they depend on
# (-am) so Phase 2 can run only the selected modules.
maven_component_build() {
    : "${REMOTE_ROOT:?}" "${REQUIRED_JAVA_MAJOR:?}" "${REQUIRED_MAVEN_VERSION:?}"
    local results="$REMOTE_ROOT/results"
    local log="$results/maven-build.log" mvn_rc=0 count_rc=0 modules=""
    local -a common=()
    local repo="$HOME/.m2/hive-ci/${BUILD_TAG:-manual}/$PROJECT"
    mkdir -p "$results" "$repo"
    component_tokens
    # ALL_MODULES=true runs the whole reactor (no -pl selection, no default module list).
    if [ "${#COMPONENT_TOKENS[@]}" -eq 0 ] && [ "${ALL_MODULES:-false}" != "true" ]; then
        case "$PROJECT" in
            # The full Flink unit suite runs for many hours. The default is flink-core.
            flink-upstream-*) COMPONENT_TOKENS=(flink-core) ;;
            # Core, SQL, and MLlib run for many hours. These modules have unit tests and finish in one batch.
            spark-upstream-*) COMPONENT_TOKENS=(common/sketch common/kvstore common/network-common common/unsafe launcher) ;;
            spark-rapids-upstream-*) COMPONENT_TOKENS=(udf-compiler) ;;
            trino-upstream-*) COMPONENT_TOKENS=(core/trino-spi core/trino-parser lib/trino-array client/trino-client) ;;
            trino-gateway-upstream-*) COMPONENT_TOKENS=(gateway-ha) ;;
            seatunnel-upstream-*) COMPONENT_TOKENS=(seatunnel-common seatunnel-api seatunnel-connectors-v2/connector-fake seatunnel-connectors-v2/connector-assert seatunnel-connectors-v2/connector-console) ;;
            nifi-upstream-*) COMPONENT_TOKENS=(nifi-commons/nifi-utils nifi-commons/nifi-expression-language nifi-commons/nifi-data-provenance-utils) ;;
            ranger-upstream-*) COMPONENT_TOKENS=(agents-common agents-audit agents-cred credentialbuilder intg ranger-common-ha ranger-metrics) ;;
            main-camel-kafka-connector) COMPONENT_TOKENS=(core) ;;
            main-druid) COMPONENT_TOKENS=(processing) ;;
            main-flink) COMPONENT_TOKENS=(flink-core) ;;
            main-hadoop) COMPONENT_TOKENS=(hadoop-common-project/hadoop-annotations hadoop-common-project/hadoop-auth) ;;
            main-hbase) COMPONENT_TOKENS=(hbase-common) ;;
            main-hbase-connectors) COMPONENT_TOKENS=(kafka) ;;
            main-hive) COMPONENT_TOKENS=(storage-api common) ;;
            main-hudi) COMPONENT_TOKENS=(hudi-common) ;;
            main-nifi) COMPONENT_TOKENS=(nifi-commons/nifi-utils nifi-commons/nifi-expression-language nifi-commons/nifi-data-provenance-utils) ;;
            main-ambari) COMPONENT_TOKENS=(ambari-utility) ;;
            main-ambari-infra) COMPONENT_TOKENS=(ambari-infra-solr-client) ;;
            main-knox) COMPONENT_TOKENS=(gateway-util-common gateway-util-configinjector) ;;
            main-livy) COMPONENT_TOKENS=(api client-common) ;;
            main-oozie) COMPONENT_TOKENS=(client) ;;
            main-ozone) COMPONENT_TOKENS=(hadoop-hdds/common) ;;
            main-phoenix) COMPONENT_TOKENS=(phoenix-core-client) ;;
            main-pinot) COMPONENT_TOKENS=(pinot-spi) ;;
            main-ranger) COMPONENT_TOKENS=(agents-common agents-audit agents-cred credentialbuilder intg ranger-common-ha ranger-metrics) ;;
            main-spark|main-spark3) COMPONENT_TOKENS=(common/sketch common/kvstore common/network-common common/unsafe launcher) ;;
            main-spark-rapids) COMPONENT_TOKENS=(udf-compiler) ;;
            main-tez) COMPONENT_TOKENS=(tez-api tez-common tez-runtime-library hadoop-shim) ;;
            main-trino) COMPONENT_TOKENS=(core/trino-spi core/trino-parser lib/trino-array client/trino-client) ;;
            main-zeppelin) COMPONENT_TOKENS=(zeppelin-interpreter zeppelin-common) ;;
            main-zookeeper) COMPONENT_TOKENS=(zookeeper-jute) ;;
        esac
    fi
    if [ "${#COMPONENT_TOKENS[@]}" -gt 0 ]; then
        modules=$(IFS=,; printf '%s' "${COMPONENT_TOKENS[*]}")
    fi
    common=(-B -ntp "-Dmaven.repo.local=$repo")
    case "$PROJECT" in
        seatunnel-upstream-*) common+=(-Dspotless.check.skip=true) ;;
    esac
    # Maven Central rate-limits this host's IP, and Celeborn loads a build
    # extension from central before any module is read. Route central through
    # the Acceldata mirror, as the HBase build does. The settings file is per
    # run, so the host's own ~/.m2/settings.xml is not changed.
    local settings="$REMOTE_ROOT/component-settings.xml"
    write_central_mirror_settings "$settings"
    common+=(--settings="$settings")
    printf 'Maven Central is served by https://repo1.acceldata.dev/repository/odp-central/ for this run.\n'
    case "$PROJECT" in
        ranger-upstream-*|main-ranger)
            ensure_python_cmds
            ensure_ranger_kylin_artifacts "$repo" "$settings"
            ;;
        zeppelin-upstream-*|nifi-upstream-*|main-zeppelin|main-nifi)
            ensure_python_cmds
            ;;
        oozie-upstream-*|main-oozie)
            ensure_oozie_txw2 "$repo" "$settings"
            ;;
        hadoop-upstream-*|main-hadoop)
            ensure_yarnpkg_on_path
            common+=(-Dfrontend.yarn.arguments="install --ignore-engines")
            ;;
    esac
    : > "$results/maven-command.txt"
    case "$PROJECT" in
        spark-upstream-*|spark-rapids-upstream-*|trino-upstream-*|trino-gateway-upstream-*)
            export MAVEN_OPTS="${MAVEN_OPTS:--Xmx4g}" ;;
        *) export MAVEN_OPTS="${MAVEN_OPTS:--Xmx2g}" ;;
    esac
    printf 'Component %s with Maven %s on Java %s. Modules: %s\n' \
        "$PROJECT" "$REQUIRED_MAVEN_VERSION" "$REQUIRED_JAVA_MAJOR" "${modules:-whole reactor}"
    printf 'Phase 1: install without tests.\n'
    if [ -n "$modules" ]; then
        run_maven_phase "$log" truncate "${common[@]}" -pl "$modules" -am -DskipTests clean install
    else
        run_maven_phase "$log" truncate "${common[@]}" -DskipTests clean install
    fi
    printf 'Maven phase 1 exit code: %s\n' "$mvn_rc"
    if [ "$mvn_rc" != "0" ]; then
        printf '%s\n' "$mvn_rc" > "$results/build-exit-code"
        exit "$mvn_rc"
    fi
    printf 'Phase 2: run the unit tests. Failures are reported by Allure, not by Maven.\n'
    if [ -n "$modules" ]; then
        run_maven_phase "$log" append "${common[@]}" -pl "$modules" \
            -DskipTests=false -Dmaven.test.skip=false -Dmaven.test.failure.ignore=true --fail-at-end test
    else
        run_maven_phase "$log" append "${common[@]}" \
            -DskipTests=false -Dmaven.test.skip=false -Dmaven.test.failure.ignore=true --fail-at-end test
    fi
    printf 'Maven exit code: %s\n' "$mvn_rc"
    printf '%s\n' "$mvn_rc" > "$results/build-exit-code"
    component_collect_reports
    component_count_tests "$results/surefire-reports" || count_rc=1
    if [ "$mvn_rc" != "0" ]; then
        exit "$mvn_rc"
    fi
    if [ "$count_rc" != "0" ]; then
        printf '1\n' > "$results/build-exit-code"
        printf 'No unit test case was reported. The run is not a pass.\n'
        exit 1
    fi
}

# Writes a Gradle init script that routes Maven Central (and JCenter) through
# the Acceldata mirror and prepends the mirror to pluginManagement/buildscript
# repositories so Gradle does not hit Maven Central's HTTP 429 rate limit.
write_gradle_mirror_init() {
    local dest="$1"
    cat > "$dest" << 'EOF'
def mirrorUrl = "https://repo1.acceldata.dev/repository/odp-central/"
def rewriteRepos = { repos ->
    repos.all { ArtifactRepository repo ->
        if (repo instanceof MavenArtifactRepository) {
            def u = repo.url.toString()
            if (u.startsWith("https://repo.maven.apache.org/maven2") ||
                u.startsWith("https://repo1.maven.org/maven2") ||
                u.startsWith("https://jcenter.bintray.com") ||
                u.startsWith("http://repo.maven.apache.org/maven2") ||
                u.startsWith("http://repo1.maven.org/maven2")) {
                repo.setUrl(mirrorUrl)
            }
        }
    }
    def m = repos.maven { url mirrorUrl }
    if (repos.size() > 1) {
        repos.remove(m)
        repos.addFirst(m)
    }
}
allprojects {
    buildscript {
        rewriteRepos(repositories)
    }
    rewriteRepos(repositories)
}
// Build scripts add their own mavenCentral() calls while they are evaluated, so
// also rewrite each project's buildscript and project repositories as they load.
gradle.beforeProject { project ->
    rewriteRepos(project.buildscript.repositories)
    rewriteRepos(project.repositories)
}
def rewriteSettings = { settings ->
    if (settings.metaClass.respondsTo(settings, 'getBuildscript')) {
        rewriteRepos(settings.buildscript.repositories)
    }
    if (settings.metaClass.respondsTo(settings, 'getPluginManagement')) {
        rewriteRepos(settings.pluginManagement.repositories)
        settings.pluginManagement.repositories.gradlePluginPortal()
    }
    if (settings.metaClass.respondsTo(settings, 'getDependencyResolutionManagement')) {
        rewriteRepos(settings.dependencyResolutionManagement.repositories)
    }
}
if (gradle.metaClass.respondsTo(gradle, 'beforeSettings')) {
    gradle.beforeSettings { settings -> rewriteSettings(settings) }
}
settingsEvaluated { settings -> rewriteSettings(settings) }
EOF
}

# Runs ./gradlew with the given arguments in $REMOTE_ROOT/source, appending to $1.
# Routes Maven Central through the Acceldata mirror and retries on HTTP 429.
run_gradle_with_retry() {
    local log="$1"; shift
    local src="$REMOTE_ROOT/source" attempt rc=0 before
    local init_script="$REMOTE_ROOT/gradle-mirror.init.gradle"
    write_gradle_mirror_init "$init_script"
    # Solr declares its repositories in build-tools/build-infra/declare-repositories.gradle
    # and uses SOLR_MAVEN_REPO_URL (or -Dsolr.maven.repo.url) in place of mavenCentral().
    # Gradle init scripts do not reach those buildscript blocks, so Solr reads the mirror here.
    export SOLR_MAVEN_REPO_URL="https://repo1.acceldata.dev/repository/odp-central/"
    local -a waits=(0 60 180 300)
    for attempt in 1 2 3 4; do
        if [ "$attempt" -gt 1 ]; then
            printf 'Gradle hit HTTP 429. Retry %s of 4 after %s seconds.\n' "$attempt" "${waits[attempt-1]}" | tee -a "$log"
            sleep "${waits[attempt-1]}"
        fi
        before=$(wc -l < "$log" 2>/dev/null | tr -d ' ' || echo 0)
        (
            cd "$src" && ./gradlew --init-script "$init_script" "$@"
        ) 2>&1 | tee -a "$log"
        rc=${PIPESTATUS[0]}
        [ "$rc" = "0" ] && return 0
        if [ "$attempt" -eq 4 ] || ! tail -n +$((before + 1)) "$log" | grep -Eq '429|Too Many Requests'; then
            return "$rc"
        fi
    done
    return "$rc"
}

# Kafka 2.8.2 (Gradle). unitTest is the project's unit-test task and excludes
# integration categories. Reports land under build/test-results/unitTest.
kafka_build() {
    : "${REMOTE_ROOT:?}"
    local src="$REMOTE_ROOT/source" results="$REMOTE_ROOT/results"
    local log="$results/gradle-build.log" rc=0 count_rc=0
    mkdir -p "$results"
    printf '1\n' > "$results/build-exit-code"
    chmod +x "$src/gradlew" 2>/dev/null || true
    printf 'Kafka 2.8.2 unitTest on Java %s\n' "${REQUIRED_JAVA_MAJOR:-11}"
    : > "$log"
    set +e
    run_gradle_with_retry "$log" unitTest --no-daemon --continue --console=plain
    rc=$?
    set -e
    printf '%s\n' "$rc" > "$results/build-exit-code"
    component_collect_reports
    component_count_tests "$results/surefire-reports" || count_rc=1
    if [ "$rc" != "0" ]; then
        exit "$rc"
    fi
    if [ "$count_rc" != "0" ]; then
        printf '1\n' > "$results/build-exit-code"
        printf 'No unit test case was reported. The run is not a pass.\n'
        exit 1
    fi
}

# Sqoop 1.4.7-rc0 is Ant + Ivy (no Gradle wrapper). XML junit reports land in build/test.
ensure_ant() {
    local tools="$HOME/hive-ci-tools" ver="1.10.14" dest ant_bin
    if command -v ant >/dev/null 2>&1; then
        printf 'Ant already on PATH: %s\n' "$(ant -version 2>&1 | head -n 1)"
        return 0
    fi
    dest="$tools/apache-ant-${ver}"
    ant_bin="$dest/bin"
    if [ ! -x "$ant_bin/ant" ]; then
        mkdir -p "$tools"
        local name="apache-ant-${ver}-bin.tar.gz"
        local base="https://archive.apache.org/dist/ant/binaries"
        curl -fsSL --retry 3 -o "$tools/$name" "$base/$name" \
            || die "Could not download Apache Ant ${ver}"
        rm -rf "$dest"
        tar -xzf "$tools/$name" -C "$tools"
        rm -f "$tools/$name"
    fi
    export PATH="$ant_bin:$PATH"
    hash -r
    command -v ant >/dev/null 2>&1 || die "ant is still not on PATH after install"
    ant -version | head -n 1
}

sqoop_ant_build() {
    : "${REMOTE_ROOT:?}"
    local src="$REMOTE_ROOT/source" results="$REMOTE_ROOT/results"
    local log="$results/ant-build.log" rc=0 count_rc=0
    mkdir -p "$results"
    printf '1\n' > "$results/build-exit-code"
    [ -f "$src/build.xml" ] || die "Sqoop Ant build.xml missing under $src"
    ensure_ant
    printf 'Ant test (xml junit) for %s on Java %s\n' "${PROJECT}" "${REQUIRED_JAVA_MAJOR:-unknown}"
    printf 'ant -Dtest.junit.output.format=xml test\n' > "$results/ant-command.txt"
    : > "$log"
    set +e
    (
        cd "$src" && ant -Dtest.junit.output.format=xml test
    ) 2>&1 | tee -a "$log"
    rc=${PIPESTATUS[0]}
    set -e
    printf '%s\n' "$rc" > "$results/build-exit-code"
    component_collect_reports
    component_count_tests "$results/surefire-reports" || count_rc=1
    if [ "$rc" != "0" ]; then
        exit "$rc"
    fi
    if [ "$count_rc" != "0" ]; then
        printf 'No unit test case was reported. The run is not a pass.\n'
        exit 1
    fi
}

# Gradle components: Gravitino and Schema Registry (upstream RC). The default is
# the test task on every module. Skipping Docker and integration tests matches
# the project's own CI.
gravitino_build() {
    : "${REMOTE_ROOT:?}"
    local src="$REMOTE_ROOT/source" results="$REMOTE_ROOT/results"
    local log="$results/gradle-build.log" rc=0 count_rc=0
    local -a tasks=() args=()
    mkdir -p "$results"
    printf '1\n' > "$results/build-exit-code"
    component_tokens
    # ALL_MODULES=true runs the full Gradle test task (no default task list).
    if [ "${#COMPONENT_TOKENS[@]}" -eq 0 ] && [ "${ALL_MODULES:-false}" != "true" ]; then
        # Default unit-test tasks for the upstream Gradle group.
        case "${PROJECT:-}" in
            main-kafka|main-kafka3|kafka-upstream-3-7-2|kafka-upstream-4-3-0) COMPONENT_TOKENS=(:clients:unitTest) ;;
            main-cruise-control|main-cruise-control3|cruise-control-upstream-2-5-84|cruise-control-upstream-2-5-137) COMPONENT_TOKENS=(:cruise-control-core:test) ;;
            main-solr) COMPONENT_TOKENS=(:solr:solrj:test) ;;
            solr-upstream-8-11-3) COMPONENT_TOKENS=(test) ;;
        esac
    fi
    if [ "${#COMPONENT_TOKENS[@]}" -gt 0 ]; then
        tasks=("${COMPONENT_TOKENS[@]}")
    else
        tasks=(test)
    fi
    args=(--no-daemon --console=plain --continue -PskipWeb=true -PskipITs -PskipDockerTests=true)
    chmod +x "$src/gradlew" 2>/dev/null || true
    printf './gradlew %s %s\n' "${args[*]}" "${tasks[*]}" > "$results/gradle-command.txt"
    printf 'Gradle %s on Java %s\n' "${tasks[*]}" "${REQUIRED_JAVA_MAJOR:-unknown}"
    : > "$log"
    set +e
    run_gradle_with_retry "$log" "${args[@]}" "${tasks[@]}"
    rc=$?
    set -e
    printf '%s\n' "$rc" > "$results/build-exit-code"
    component_collect_reports
    component_count_tests "$results/surefire-reports" || count_rc=1
    if [ "$rc" != "0" ]; then
        exit "$rc"
    fi
    if [ "$count_rc" != "0" ]; then
        printf 'No unit test case was reported. The run is not a pass.\n'
        exit 1
    fi
}

# YuniKorn core is a Go module. Upstream has no version in the component table,
# so this tracks the latest release tag, v1.10.0, which requires Go 1.26.
install_pinned_go() {
    local tools="$1" arch triple expected archive actual dest
    dest="$tools/go-1.26.0"
    if [ -x "$dest/bin/go" ]; then
        printf 'Reusing Go 1.26.0 at %s\n' "$dest"
        return 0
    fi
    arch=$(uname -m)
    case "$arch" in
        x86_64) triple=amd64; expected=aac1b08a0fb0c4e0a7c1555beb7b59180b05dfc5a3d62e40e9de90cd42f88235 ;;
        aarch64) triple=arm64; expected=bd03b694903d126c588c378e72d3545549935d3982635ba3f7a964c9fa23fe3b9 ;;
        *) die "No Go build for architecture $arch" ;;
    esac
    printf 'Installing Go 1.26.0 under %s\n' "$dest"
    archive="$tools/go1.26.0.linux-${triple}.tar.gz"
    curl -fsSL --retry 5 --retry-delay 10 --retry-connrefused -o "$archive" \
        "https://go.dev/dl/go1.26.0.linux-${triple}.tar.gz" \
        || die "Could not download Go 1.26.0. Allow outbound HTTPS to go.dev."
    actual=$(file_sha256 "$archive")
    [ "$actual" = "$expected" ] || die "Go archive checksum mismatch; refusing to install"
    rm -rf "$dest"
    mkdir -p "$dest"
    tar -xzf "$archive" -C "$dest" --strip-components=1
    rm -f "$archive"
    [ -x "$dest/bin/go" ] || die "Go 1.26.0 did not install a go binary"
}

yunikorn_bootstrap_tools() {
    : "${REMOTE_ROOT:?}"
    local tools="$HOME/hive-ci-tools" env_file="$REMOTE_ROOT/tools-env.sh" git_bin=""
    mkdir -p "$tools"
    exec 9>"$tools/.bootstrap.lock"
    if command -v flock >/dev/null 2>&1; then
        flock 9
    fi
    command -v curl >/dev/null 2>&1 || die "curl is required on the target to download Go"
    command -v tar >/dev/null 2>&1 || die "tar is required on the target"
    install_pinned_go "$tools"
    if ! command -v git >/dev/null 2>&1; then
        if ! try_package_git; then
            install_user_git "$tools"
        fi
        hash -r
        command -v git >/dev/null 2>&1 || die "git is still not on PATH"
    fi
    git_bin=$(dirname "$(abs_bin git)")
    if command -v flock >/dev/null 2>&1; then
        flock -u 9
    fi
    exec 9>&-
    umask 077
    {
        printf 'export GOROOT=%q\n' "$tools/go-1.26.0"
        printf 'export PATH=%q:%q:"$PATH"\n' "$tools/go-1.26.0/bin" "$git_bin"
        printf 'export GOPROXY=%q\n' "https://proxy.golang.org,direct"
    } > "$env_file"
    # shellcheck disable=SC1090
    . "$env_file"
    hash -r
    go version
    printf 'Tool bootstrap finished. Environment file: %s\n' "$env_file"
}

yunikorn_verify_tools() {
    : "${REMOTE_ROOT:?}"
    mkdir -p "$REMOTE_ROOT/results"
    command -v go >/dev/null 2>&1 || die "go is not on PATH"
    local ver
    ver=$(go env GOVERSION 2>/dev/null || go version)
    printf 'go_version=%s\n' "$ver"
    case "$ver" in
        go1.26*|go1.27*) ;;
        *) die "Go 1.26 or newer is required for YuniKorn 1.10.0. Found ${ver}." ;;
    esac
    printf 'Tools accepted: %s\n' "$ver"
}

# Matches upstream `make test` without -race, so a C compiler is not required.
# Test failures stay in the JUnit XML. The build fails only when no test ran.
yunikorn_build() {
    : "${REMOTE_ROOT:?}"
    local src="$REMOTE_ROOT/source" results="$REMOTE_ROOT/results" rc=0 count_rc=0
    mkdir -p "$results/surefire-reports"
    printf '1\n' > "$results/build-exit-code"
    [ -f "$src/go.mod" ] || die "YuniKorn source was not checked out"
    export DEADLOCK_DETECTION_ENABLED=true
    export DEADLOCK_TIMEOUT_SECONDS=10
    export DEADLOCK_EXIT=true
    printf 'go test -tags deadlock ./pkg/...\n' > "$results/go-command.txt"
    set +e
    ( cd "$src" && go test -json -count=1 -tags deadlock ./pkg/... ) > "$results/go-test.json"
    rc=$?
    set -e
    printf 'go test exit code: %s\n' "$rc"
    python3 - "$results/go-test.json" "$results/surefire-reports/TEST-yunikorn.xml" << 'PY'
import json, sys
src, dest = sys.argv[1], sys.argv[2]
cases = {}
order = []
for line in open(src, encoding="utf-8", errors="replace"):
    line = line.strip()
    if not line:
        continue
    try:
        ev = json.loads(line)
    except Exception:
        continue
    name = ev.get("Test")
    if not name:
        continue
    key = (ev.get("Package") or "", name)
    act = ev.get("Action")
    if key not in cases:
        cases[key] = {"pkg": key[0], "name": name, "out": [], "status": "", "time": 0}
        order.append(key)
    rec = cases[key]
    if act == "output":
        rec["out"].append(ev.get("Output") or "")
    elif act in ("pass", "fail", "skip"):
        rec["status"] = act
        rec["time"] = ev.get("Elapsed") or 0

def esc(s):
    s = (s or "").replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;").replace('"', "&quot;")
    return "".join(ch for ch in s if ch in ("\t", "\n", "\r") or ord(ch) >= 0x20)

rows = []
failed = skipped = 0
for key in order:
    rec = cases[key]
    body = ""
    if rec["status"] == "fail" or rec["status"] == "":
        failed += 1
        body = "<failure message=\"failed\">%s</failure>" % esc("".join(rec["out"])[-4000:])
    elif rec["status"] == "skip":
        skipped += 1
        body = "<skipped/>"
    rows.append('<testcase classname="%s" name="%s" time="%s">%s</testcase>' % (
        esc(rec["pkg"]), esc(rec["name"]), rec["time"], body))
open(dest, "w", encoding="utf-8").write(
    '<?xml version="1.0" encoding="UTF-8"?>\n'
    '<testsuite name="yunikorn" tests="%d" failures="%d" skipped="%d">\n%s\n</testsuite>\n' % (
        len(rows), failed, skipped, "\n".join(rows)))
print("go junit cases=%d failures=%d skipped=%d" % (len(rows), failed, skipped))
PY
    component_count_tests "$results/surefire-reports" || count_rc=1
    if [ "$count_rc" = "0" ]; then
        printf '0\n' > "$results/build-exit-code"
        return 0
    fi
    printf '%s\n' "${rc:-1}" > "$results/build-exit-code"
    printf 'No YuniKorn unit test case was reported.\n'
    exit 1
}

# Installs the pinned uv under $1/uv-<version> when it is missing. Sets PINNED_UV_DIR.
install_pinned_uv() {
    local tools="$1" arch triple expected archive actual
    PINNED_UV_DIR="$tools/uv-${UV_VERSION}"
    if [ -x "$PINNED_UV_DIR/uv" ]; then
        printf 'uv %s already under %s\n' "$UV_VERSION" "$PINNED_UV_DIR"
        return 0
    fi
    arch=$(uname -m)
    case "$arch" in
        x86_64) triple=x86_64-unknown-linux-gnu; expected=$UV_SHA256_X86_64 ;;
        aarch64) triple=aarch64-unknown-linux-gnu; expected=$UV_SHA256_AARCH64 ;;
        *) die "No uv build for architecture $arch" ;;
    esac
    printf 'Installing uv %s under %s\n' "$UV_VERSION" "$PINNED_UV_DIR"
    mkdir -p "$PINNED_UV_DIR"
    archive="$PINNED_UV_DIR/uv.tar.gz"
    curl -fsSL --retry 5 --retry-delay 10 --retry-connrefused -o "$archive" \
        "https://github.com/astral-sh/uv/releases/download/${UV_VERSION}/uv-${triple}.tar.gz" \
        || die "Could not download uv ${UV_VERSION} from github.com. Allow outbound HTTPS to github.com."
    actual=$(file_sha256 "$archive")
    [ "$actual" = "$expected" ] || die "uv archive checksum mismatch; refusing to install"
    tar -xzf "$archive" -C "$PINNED_UV_DIR" --strip-components=1
    rm -f "$archive"
    chmod 755 "$PINNED_UV_DIR/uv"
}

# Installs the pinned Node.js 24 under $1 when it is missing. Sets PINNED_NODE_BIN.
install_pinned_node() {
    local tools="$1" arch triple expected dir archive actual
    arch=$(uname -m)
    case "$arch" in
        x86_64) triple=linux-x64; expected=$NODE_SHA256_X86_64 ;;
        aarch64) triple=linux-arm64; expected=$NODE_SHA256_AARCH64 ;;
        *) die "No Node.js build for architecture $arch" ;;
    esac
    dir="$tools/node-${NODE_VERSION}-${triple}"
    if [ ! -x "$dir/bin/node" ]; then
        command -v xz >/dev/null 2>&1 || die "xz is required on the target to unpack Node.js"
        archive="$tools/node-${NODE_VERSION}-${triple}.tar.xz"
        printf 'Installing Node.js %s under %s\n' "$NODE_VERSION" "$dir"
        curl -fsSL --retry 5 --retry-delay 10 --retry-connrefused -o "$archive" \
            "https://nodejs.org/dist/${NODE_VERSION}/node-${NODE_VERSION}-${triple}.tar.xz" \
            || die "Could not download Node.js ${NODE_VERSION} from nodejs.org. Allow outbound HTTPS to nodejs.org."
        actual=$(file_sha256 "$archive")
        [ "$actual" = "$expected" ] || die "Node.js archive checksum mismatch; refusing to install"
        rm -rf "$dir" && mkdir -p "$dir"
        tar -xJf "$archive" -C "$dir" --strip-components=1
        rm -f "$archive"
    fi
    PINNED_NODE_BIN="$dir/bin"
}

# Puts git on PATH (OS package or user build) and sets GIT_BIN_DIR.
ensure_git_on_path() {
    local tools="$1"
    if command -v git >/dev/null 2>&1; then
        printf 'Git already on PATH: %s\n' "$(git --version)"
    else
        printf 'Git is not installed. Trying the OS package, then a user-level Git under %s\n' "$tools"
        if ! try_package_git; then
            install_user_git "$tools"
        fi
        hash -r
    fi
    command -v git >/dev/null 2>&1 || die "git is still not on PATH"
    GIT_BIN_DIR=$(dirname "$(abs_bin git)")
}

jupyterhub_bootstrap_tools() {
    local tools="$HOME/hive-ci-tools"
    local env_file="${REMOTE_ROOT:?}/tools-env.sh"
    local py_version="3.12" node_bin=""
    mkdir -p "$tools" "$REMOTE_ROOT/results"
    exec 9>"$tools/.bootstrap.lock"
    if command -v flock >/dev/null 2>&1; then
        flock 9
    fi
    command -v curl >/dev/null 2>&1 || die "curl is required on the target to download uv, Python, and Node.js"
    command -v tar >/dev/null 2>&1 || die "tar is required on the target"
    ensure_git_on_path "$tools"
    install_pinned_uv "$tools"
    export UV_CACHE_DIR="$tools/uv-cache"
    export UV_PYTHON_INSTALL_DIR="$tools/uv-python"
    if ! "$PINNED_UV_DIR/uv" python find "$py_version" >/dev/null 2>&1; then
        printf 'Python %s not found. Installing a managed build under %s\n' "$py_version" "$UV_PYTHON_INSTALL_DIR"
        "$PINNED_UV_DIR/uv" python install "$py_version" \
            || die "Could not install Python $py_version with uv. Allow outbound HTTPS to github.com."
    fi
    if command -v node >/dev/null 2>&1 && command -v npm >/dev/null 2>&1 \
        && [ "$(node --version | cut -d. -f1)" = "v24" ]; then
        printf 'Node.js already on PATH: %s\n' "$(node --version)"
        node_bin=$(dirname "$(abs_bin node)")
    else
        install_pinned_node "$tools"
        node_bin="$PINNED_NODE_BIN"
    fi
    if command -v flock >/dev/null 2>&1; then
        flock -u 9
    fi
    exec 9>&-
    umask 077
    {
        printf 'export UV_CACHE_DIR=%q\n' "$UV_CACHE_DIR"
        printf 'export UV_PYTHON_INSTALL_DIR=%q\n' "$UV_PYTHON_INSTALL_DIR"
        printf 'export PATH=%q:%q:%q:"$PATH"\n' "$PINNED_UV_DIR" "$node_bin" "$GIT_BIN_DIR"
    } > "$env_file"
    printf 'Tool bootstrap finished (uv, Python %s, Node.js, Git). Environment file: %s\n' "$py_version" "$env_file"
}

jupyterhub_verify_tools() {
    local out="$REMOTE_ROOT/results/environment.properties"
    local py_bin py_version node_version
    mkdir -p "$REMOTE_ROOT/results"
    {
        printf 'hostname=%s\n' "$(hostname)"
        printf 'cluster_ip=%s\n' "$CLUSTER_IP"
        printf 'os=%s\n' "$OS"
        printf 'project=%s\n' "$PROJECT"
    } > "$out"
    command -v uv >/dev/null 2>&1 || die "uv is not on PATH. The tools stage did not finish."
    py_bin=$(uv python find 3.12) || die "Python 3.12 is not available to uv"
    py_version=$("$py_bin" --version 2>&1 | awk '{print $2}')
    case "$py_version" in
        3.12.*) ;;
        *) die "Python 3.12 is required. uv found $py_version at $py_bin" ;;
    esac
    command -v node >/dev/null 2>&1 && command -v npm >/dev/null 2>&1 || die "Node.js 24 and npm are required on PATH"
    node_version=$(node --version)
    case "$node_version" in
        v24.*) ;;
        *) die "Node.js 24 is required. Found $node_version." ;;
    esac
    command -v git >/dev/null 2>&1 || die "git is not installed on the target"
    {
        printf 'uv_version=%s\n' "$(uv --version | awk '{print $2}')"
        printf 'python_bin=%s\n' "$py_bin"
        printf 'python_version=%s\n' "$py_version"
        printf 'node_version=%s\n' "$node_version"
        printf 'git_version=%s\n' "$(git --version | awk '{print $3}')"
    } >> "$out"
    printf 'Tools accepted: uv, Python %s, Node.js %s, Git\n' "$py_version" "$node_version"
}

# JupyterHub unit tests (pytest jupyterhub/tests). The JupyterHub test extra is
# installed editable, and configurable-http-proxy is installed for the proxy tests.
# Browser tests (playwright) are not run.
jupyterhub_build() {
    : "${REMOTE_ROOT:?}"
    local version src results venv py log rc=0 count_rc=0 found xml
    local -a targets=()
    version=$(jupyterhub_version)
    src="$REMOTE_ROOT/source"
    results="$REMOTE_ROOT/results"
    venv="$REMOTE_ROOT/venv-jupyterhub-${version}"
    py="$venv/bin/python"
    log="$results/jupyterhub-build.log"
    xml="$results/pytest-reports/TEST-jupyterhub-${version}-unit.xml"
    mkdir -p "$results/pytest-reports"
    printf '1\n' > "$results/build-exit-code"
    : > "$log"
    [ -f "$src/pyproject.toml" ] || die "Source was not checked out"
    # JupyterHub computes __version__ from version_info in _version.py, so that
    # file has no literal version. The version under [project] in pyproject.toml is the literal one.
    found=$(awk -F'"' '/^\[project\]/ {p=1; next} /^\[/ {p=0} p && /^version *= *"/ {print $2; exit}' "$src/pyproject.toml" 2>/dev/null || true)
    [ "$found" = "$version" ] || die "The checkout reports JupyterHub '$found', not $version. Check the tag."
    component_tokens
    if [ "${#COMPONENT_TOKENS[@]}" -gt 0 ]; then
        targets=("${COMPONENT_TOKENS[@]}")
    else
        targets=(jupyterhub/tests)
    fi
    printf 'JupyterHub %s on Python 3.12. Test paths: %s\n' "$version" "${targets[*]}" | tee -a "$log"
    rm -rf "$venv"
    # The host Python 3.12 is linked to an older libexpat, so pyexpat fails
    # inside the upgrade tests. Use uv's own CPython instead.
    export UV_PYTHON_PREFERENCE=only-managed
    uv python install 3.12 2>&1 | tee -a "$log"
    uv venv --python 3.12 "$venv" 2>&1 | tee -a "$log"
    local attempt=1
    while true; do
        if uv pip install --python "$py" -e "${src}[test]" 2>&1 | tee -a "$log"; then
            break
        fi
        if [ "$attempt" -ge 3 ]; then
            printf '2\n' > "$results/build-exit-code"
            die "Could not install JupyterHub ${version} after ${attempt} attempts"
        fi
        printf 'JupyterHub install failed (attempt %s). Retrying.\n' "$attempt" | tee -a "$log"
        attempt=$((attempt + 1))
        sleep $((attempt * 20))
    done
    export PATH="$venv/bin:$PATH"
    (cd "$src" && npm install) 2>&1 | tee -a "$log"
    npm install --prefix "$REMOTE_ROOT/node-tools" configurable-http-proxy 2>&1 | tee -a "$log"
    export PATH="$REMOTE_ROOT/node-tools/node_modules/.bin:$PATH"
    command -v configurable-http-proxy >/dev/null 2>&1 || die "configurable-http-proxy was not installed"
    set +e
    (
        cd "$src" && "$py" -m pytest "${targets[@]}" -p no:cacheprovider -q --junitxml="$xml"
    ) 2>&1 | tee -a "$log"
    rc=${PIPESTATUS[0]}
    set -e
    printf '%s\n' "$rc" > "$results/build-exit-code"
    component_count_tests "$results/pytest-reports" || count_rc=1
    if [ "$rc" != "0" ]; then
        exit "$rc"
    fi
    if [ "$count_rc" != "0" ]; then
        printf '1\n' > "$results/build-exit-code"
        printf 'No unit test case was reported. The run is not a pass.\n'
        exit 1
    fi
}

# ClickHouse does not install its toolchain. The checks below fail early,
# with a list of what is missing, when the target lacks it.
clickhouse_find_clang() {
    local c major
    CH_CC=""
    CH_CXX=""
    for c in clang-19 clang; do
        if command -v "$c" >/dev/null 2>&1; then
            major=$("$c" --version 2>/dev/null | sed -n 's/.*version \([0-9][0-9]*\).*/\1/p' | head -n 1)
            if [ -n "$major" ] && [ "$major" -ge 19 ]; then
                CH_CC="$c"
                CH_CXX="${c/clang/clang++}"
                return 0
            fi
        fi
    done
    return 1
}

clickhouse_check_tools() {
    local missing="" t
    for t in cmake ninja python3 git nasm yasm gawk; do
        command -v "$t" >/dev/null 2>&1 || missing="$missing $t"
    done
    [ -z "$missing" ] || die "ClickHouse needs these tools on the SSH PATH:${missing}. Install them with the OS package manager. The pipeline does not install them."
    if ! clickhouse_find_clang; then
        local hint="" cl19 out libs
        cl19=$(command -v clang-19 2>/dev/null || true)
        if [ -n "$cl19" ]; then
            # Every substitution ends in "|| true": the script runs with set -e, and
            # a grep with no match must not end the run before die prints the message.
            out=$("$cl19" --version 2>&1 | head -n 2 | tr '\n' ' ' || true)
            libs=$(ldd "$cl19" 2>&1 | grep 'not found' | tr '\n' ' ' || true)
            hint=" clang-19 at ${cl19} reports: ${out} Missing libraries: ${libs:-none}"
        fi
        die "ClickHouse needs clang 19 or newer on the SSH PATH (clang-19 or clang). GCC is not supported.${hint}"
    fi
}

# Installs clang 19 from conda-forge under $1 when no clang 19 is on the PATH.
# micromamba is downloaded and checked against its pinned SHA-256 first. Sets
# PINNED_LLVM_BIN to the environment's bin directory.
install_pinned_clang() {
    local tools="$1" arch mm mm_part actual env avail_kb probe missing verb
    env="$tools/clang-${CLANG_VERSION}-env"
    PINNED_LLVM_BIN="$env/bin"
    arch=$(uname -m)
    [ "$arch" = "x86_64" ] || die "The pinned clang 19 install is for x86_64 only. This host is $arch. Install clang 19 on the target."
    mkdir -p "$tools"
    if [ ! -x "$PINNED_LLVM_BIN/clang-19" ] || [ ! -x "$PINNED_LLVM_BIN/clang++" ] || [ ! -x "$PINNED_LLVM_BIN/ld.lld" ]; then
        avail_kb=$(df -Pk "$tools" | awk 'NR==2 {print $4}')
        [ "${avail_kb:-0}" -ge 3145728 ] || die "clang ${CLANG_VERSION} needs about 3 GB free under $tools. Free space or point HOME at a larger disk."
        mm="$tools/micromamba-${MICROMAMBA_VERSION}"
        if [ ! -x "$mm" ]; then
            mm_part="$mm.part"
            curl -fsSL --retry 5 --retry-delay 10 --retry-connrefused -o "$mm_part" \
                "https://github.com/mamba-org/micromamba-releases/releases/download/${MICROMAMBA_VERSION}/micromamba-linux-64" \
                || die "Could not download micromamba ${MICROMAMBA_VERSION} from github.com. Allow outbound HTTPS to github.com."
            actual=$(file_sha256 "$mm_part")
            [ "$actual" = "$MICROMAMBA_SHA256_X86_64" ] || die "micromamba checksum mismatch; refusing to run it"
            chmod 755 "$mm_part"
            mv "$mm_part" "$mm"
        fi
        # ClickHouse links with LLVM's LLD and looks for ld.lld on the PATH, so lld is
        # part of the environment. An environment from an earlier run gets lld added.
        printf 'Installing clang %s and lld from conda-forge under %s. This takes a few minutes on the first run.\n' "$CLANG_VERSION" "$env"
        if [ -d "$env/conda-meta" ]; then
            verb=install
        else
            verb=create
        fi
        "$mm" "$verb" -y -q -r "$tools/mamba" -p "$env" -c conda-forge --override-channels \
            "clang=${CLANG_VERSION}" "clangxx=${CLANG_VERSION}" "lld=${CLANG_VERSION}" \
            || die "micromamba could not set up the clang ${CLANG_VERSION} environment. See the log above."
    fi
    [ -x "$PINNED_LLVM_BIN/clang-19" ] || die "The clang environment has no clang-19 in $PINNED_LLVM_BIN"
    [ -x "$PINNED_LLVM_BIN/ld.lld" ] || die "The clang environment has no ld.lld in $PINNED_LLVM_BIN"
    # Run the compiler now, so a loader error (for example a missing shared library)
    # is reported with its text instead of a generic message later.
    if ! probe=$("$PINNED_LLVM_BIN/clang-19" --version 2>&1); then
        missing=$(ldd "$PINNED_LLVM_BIN/clang-19" 2>/dev/null | grep 'not found' || true)
        die "The clang environment was created, but clang-19 does not run on this host: $(printf '%s' "$probe" | head -n 2) ${missing:+Missing libraries: $missing}"
    fi
    printf 'clang-19 runs: %s\n' "$(printf '%s' "$probe" | head -n 1)"
}

clickhouse_bootstrap_tools() {
    local tools="$HOME/hive-ci-tools"
    mkdir -p "$tools" "$REMOTE_ROOT/results"
    ensure_git_on_path "$tools"
    if ! clickhouse_find_clang; then
        install_pinned_clang "$tools"
        export PATH="$PINNED_LLVM_BIN:$PATH"
    fi
    clickhouse_check_tools
    umask 077
    if [ -n "${PINNED_LLVM_BIN:-}" ]; then
        printf 'export PATH=%q:%q:"$PATH"\n' "$PINNED_LLVM_BIN" "$GIT_BIN_DIR" > "${REMOTE_ROOT:?}/tools-env.sh"
    else
        printf 'export PATH=%q:"$PATH"\n' "$GIT_BIN_DIR" > "${REMOTE_ROOT:?}/tools-env.sh"
    fi
    printf 'Tool check finished. C++ compiler: %s\n' "$CH_CXX"
}

clickhouse_verify_tools() {
    local out="$REMOTE_ROOT/results/environment.properties"
    mkdir -p "$REMOTE_ROOT/results"
    {
        printf 'hostname=%s\n' "$(hostname)"
        printf 'cluster_ip=%s\n' "$CLUSTER_IP"
        printf 'os=%s\n' "$OS"
        printf 'project=%s\n' "$PROJECT"
    } > "$out"
    clickhouse_check_tools
    {
        printf 'cmake_version=%s\n' "$(cmake --version | head -n 1 | awk '{print $3}')"
        printf 'ninja_version=%s\n' "$(ninja --version)"
        printf 'cxx_compiler=%s\n' "$("$CH_CXX" --version | head -n 1)"
        printf 'git_version=%s\n' "$(git --version | awk '{print $3}')"
    } >> "$out"
    printf 'Tools accepted: cmake, ninja, %s, git\n' "$CH_CXX"
}

# ClickHouse's submodules are needed for the build (124 at this tag). A shallow
# clone of the main repository does not include them.
clickhouse_submodules() {
    local attempt
    for attempt in 1 2; do
        if git -C "$REMOTE_ROOT/source" submodule update --init --recursive --depth 1 --jobs 8; then
            return 0
        fi
        printf 'git submodule update failed (attempt %s)\n' "$attempt"
        sleep 5
    done
    die "ClickHouse submodules did not download. The build needs every submodule."
}

# Builds the unit test binary unit_tests_dbms (Google Test) and runs it.
# COMPONENT_TEST_MODULES, when set, is a gtest filter (for example DB::*). Its
# tokens are joined with ':' as gtest expects.
clickhouse_build() {
    : "${REMOTE_ROOT:?}"
    local src="$REMOTE_ROOT/source" build="$REMOTE_ROOT/build-clickhouse"
    local results="$REMOTE_ROOT/results"
    local log="$results/clickhouse-build.log" rc=0 count_rc=0 bin filter="" xml
    local -a gargs=()
    mkdir -p "$results/surefire-reports"
    # Written first, so a failure before gtest finishes is reported as a failed build,
    # not as BUILD_NOT_RUN. Replaced below with the real gtest exit code.
    printf '1\n' > "$results/build-exit-code"
    clickhouse_check_tools
    component_tokens
    if [ "${#COMPONENT_TOKENS[@]}" -gt 0 ]; then
        filter=$(IFS=:; printf '%s' "${COMPONENT_TOKENS[*]}")
    fi
    printf 'ClickHouse %s with %s. Target: unit_tests_dbms. gtest filter: %s\n' \
        "$PROJECT" "$CH_CXX" "${filter:-none}" | tee "$log"
    set +e
    (
        cmake -S "$src" -B "$build" -G Ninja \
            -DCMAKE_C_COMPILER="$CH_CC" -DCMAKE_CXX_COMPILER="$CH_CXX" -DENABLE_TESTS=1 \
            -DCOMPILER_CACHE=disabled &&
        cmake --build "$build" --target unit_tests_dbms -j "$(nproc)"
    ) 2>&1 | tee -a "$log"
    rc=${PIPESTATUS[0]}
    set -e
    if [ "$rc" != "0" ]; then
        exit "$rc"
    fi
    bin=$(find "$build" -type f -name unit_tests_dbms -perm -u+x | head -n 1)
    [ -n "$bin" ] || die "unit_tests_dbms was not built"
    xml="$results/surefire-reports/TEST-clickhouse-${PROJECT}-unit_tests_dbms.xml"
    gargs=("--gtest_output=xml:$xml")
    if [ -n "$filter" ]; then
        gargs+=("--gtest_filter=$filter")
    fi
    set +e
    (
        cd "$src" && "$bin" "${gargs[@]}"
    ) 2>&1 | tee -a "$log"
    rc=${PIPESTATUS[0]}
    set -e
    printf '%s\n' "$rc" > "$results/build-exit-code"
    component_count_tests "$results/surefire-reports" || count_rc=1
    if [ "$rc" != "0" ]; then
        exit "$rc"
    fi
    if [ "$count_rc" != "0" ]; then
        printf 'No unit test case was reported. The run is not a pass.\n'
        exit 1
    fi
}

case "$PHASE" in
    self-test) self_test ;;
    connect) phase_connect ;;
    check-os) phase_check_os ;;
    bootstrap-tools) phase_bootstrap_tools ;;
    verify-tools) phase_verify_tools ;;
    checkout) phase_checkout ;;
    build) phase_build ;;
    pack) phase_pack ;;
    cleanup) phase_cleanup ;;
    remote-check-os) remote_check_os ;;
    remote-bootstrap-tools) remote_bootstrap_tools ;;
    remote-verify-tools) remote_verify_tools ;;
    remote-checkout) remote_checkout ;;
    remote-build) remote_build ;;
    remote-pack) remote_pack ;;
    *)
        printf 'Usage: %s <connect|check-os|verify-tools|checkout|build|pack|cleanup|self-test>\n' "$0" >&2
        exit 64
        ;;
esac
