#!/usr/bin/env bats
# update-ca-bundle and podman-trust-cas (shell/platform/macos/ca-bundle.sh),
# and the .zprofile lines that use the bundle. The keychains are a stub
# `security` serving certificates made here, so the result doesn't depend on
# the Mac running the tests.

setup() {
    [[ "$OSTYPE" == darwin* ]] || skip "macOS only"
    ROOT="$(cd "${BATS_TEST_DIRNAME}/.." && pwd)"
    TEST_HOME=$(mktemp -d)
    PKI="${TEST_HOME}/pki"
    STUBS="${TEST_HOME}/stubs"
    STUB_LOG="${TEST_HOME}/stub.log"
    mkdir -p "$PKI" "$STUBS"
    export STUB_LOG PKI
    export NS_BOOTSTRAP_CA_BUNDLE="${TEST_HOME}/ca-bundle.pem"

    # Apple's store: one root. System keychain: a root macOS trusts for TLS
    # with an intermediate under it, a root trusted only for other uses with
    # its own intermediate, a server certificate, and the trusted root again.
    ca apple-root "Apple Store Root"
    ca it-root "IT Trusted Root"
    ca it-inter "IT Issuing CA" it-root
    ca mdm-root "MDM Root"
    ca mdm-inter "MDM Issuing CA" mdm-root
    leaf server "server.example.test" it-inter
    cat "${PKI}/apple-root.pem" > "${PKI}/apple.pem"
    cat "${PKI}"/{it-root,it-inter,mdm-root,mdm-inter,server,it-root}.pem > "${PKI}/system.pem"

    # Trusted: Apple's root under the basic policy, the IT root under ssl.
    cat > "${STUBS}/security" <<'EOF'
#!/usr/bin/env bash
case "$1" in
    find-certificate)
        case "${!#}" in
            *SystemRootCertificates*) cat "${PKI}/apple.pem" ;;
            *System.keychain) cat "${PKI}/system.pem" ;;
        esac ;;
    verify-cert)
        shift; cert="" policy=""
        while [ $# -gt 0 ]; do
            case "$1" in -c) cert=$2; shift ;; -p) policy=$2; shift ;; esac
            shift
        done
        subject=$(openssl x509 -in "$cert" -noout -subject)
        echo "verify ${policy} ${subject##*CN*=}" >> "$STUB_LOG"
        case "${policy}:${subject}" in
            basic:*"Apple Store Root"*|ssl:*"IT Trusted Root"*) exit 0 ;;
        esac
        exit 1 ;;
esac
EOF
    chmod 755 "${STUBS}/security"
    export PATH="${STUBS}:${PATH}"
    source "${ROOT}/shell/platform/macos/ca-bundle.sh"
}

teardown() {
    [[ -n "${TEST_HOME:-}" ]] && rm -rf "$TEST_HOME"
}

ca() {   # NAME CN [ISSUER]
    if [[ -z "${3:-}" ]]; then
        openssl req -x509 -newkey rsa:2048 -nodes -days 30 -subj "/CN=$2" \
            -addext basicConstraints=critical,CA:TRUE -keyout "${PKI}/$1.key" -out "${PKI}/$1.pem" 2>/dev/null
    else
        openssl req -newkey rsa:2048 -nodes -subj "/CN=$2" -keyout "${PKI}/$1.key" -out "${PKI}/$1.csr" 2>/dev/null
        printf 'basicConstraints=critical,CA:TRUE\n' > "${PKI}/$1.ext"
        openssl x509 -req -in "${PKI}/$1.csr" -CA "${PKI}/$3.pem" -CAkey "${PKI}/$3.key" -CAcreateserial \
            -days 30 -extfile "${PKI}/$1.ext" -out "${PKI}/$1.pem" 2>/dev/null
    fi
}

leaf() {   # NAME CN ISSUER
    openssl req -newkey rsa:2048 -nodes -subj "/CN=$2" -keyout "${PKI}/$1.key" -out "${PKI}/$1.csr" 2>/dev/null
    openssl x509 -req -in "${PKI}/$1.csr" -CA "${PKI}/$3.pem" -CAkey "${PKI}/$3.key" -CAcreateserial \
        -days 30 -out "${PKI}/$1.pem" 2>/dev/null
}

subjects() {   # PEM: one CN per line, sorted
    local tmp; tmp=$(mktemp -d)
    awk -v d="$tmp" '/BEGIN CERT/{n++; f=sprintf("%s/%03d", d, n)} f{print > f} /END CERT/{close(f); f=""}' "$1"
    for f in "$tmp"/*; do openssl x509 -in "$f" -noout -subject | sed 's/.*CN *= *//'; done | sort
    rm -rf "$tmp"
}

@test "the bundle holds the roots macOS trusts for TLS and the CAs under them, once each" {
    run update-ca-bundle
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"2 trust anchors and 1 intermediate CAs"* ]]
    [[ "$(subjects "$NS_BOOTSTRAP_CA_BUNDLE")" == "$(printf '%s\n' "Apple Store Root" "IT Issuing CA" "IT Trusted Root")" ]]
}

@test "Apple's roots are checked with the basic policy, the System keychain's with ssl" {
    run update-ca-bundle
    [[ "$status" -eq 0 ]]
    grep -qx "verify basic Apple Store Root" "$STUB_LOG"
    grep -qx "verify ssl IT Trusted Root" "$STUB_LOG"
    grep -qx "verify ssl MDM Root" "$STUB_LOG"
    run grep -E "IT Issuing CA|server.example.test" "$STUB_LOG"
    [[ "$status" -eq 1 ]]
}

@test "the bundle verifies a server certificate whose chain leaves out the intermediate" {
    update-ca-bundle >/dev/null
    openssl verify -CAfile "$NS_BOOTSTRAP_CA_BUNDLE" "${PKI}/server.pem"
    run openssl verify -CAfile "${PKI}/apple.pem" "${PKI}/server.pem"
    [[ "$status" -ne 0 ]]
}

@test "with no trusted CA found, an existing bundle is left alone" {
    printf 'previous\n' > "$NS_BOOTSTRAP_CA_BUNDLE"
    : > "${PKI}/apple.pem"
    : > "${PKI}/system.pem"
    run update-ca-bundle
    [[ "$status" -eq 1 ]]
    [[ "$(cat "$NS_BOOTSTRAP_CA_BUNDLE")" == previous ]]
}

@test "Java gets the same certificates as a PKCS12 truststore" {
    jh=$(/usr/libexec/java_home 2>/dev/null) || skip "no JDK"
    run update-ca-bundle
    [[ "$status" -eq 0 ]]
    [[ "$output" == *"systemProp.javax.net.ssl.trustStore=${TEST_HOME}/ca-bundle.p12"* ]]
    "${jh}/bin/keytool" -list -keystore "${TEST_HOME}/ca-bundle.p12" -storepass changeit \
        | grep -q "Your keystore contains 3 entries"
}

@test "podman-trust-cas sends the bundle to the machine's trust store" {
    printf '#!/usr/bin/env bash\necho "podman $*" >> "$STUB_LOG"\ncat > "${STUB_LOG}.stdin"\n' > "${STUBS}/podman"
    chmod 755 "${STUBS}/podman"
    run podman-trust-cas
    [[ "$status" -eq 1 && "$output" == *"run update-ca-bundle first"* ]]
    update-ca-bundle >/dev/null
    run podman-trust-cas other-machine
    [[ "$status" -eq 0 ]]
    grep -q "^podman machine ssh other-machine -- .*/etc/pki/ca-trust/source/anchors/.*update-ca-trust" "$STUB_LOG"
    cmp "$NS_BOOTSTRAP_CA_BUNDLE" "${STUB_LOG}.stdin"
}

zprofile_tls() {   # the .zprofile lines for the bundle, run alone in zsh
    local block
    block=$(sed -n '/^# ─── TLS-inspecting proxy/,/^unset _ns_ca/p' "${ROOT}/dotfiles/shell/.zprofile")
    HOME="$TEST_HOME" zsh -f -c "${block}"$'\n''print -r -- "${SSL_CERT_FILE-unset}"'
}

@test ".zprofile points SSL_CERT_FILE at the bundle only once it exists, and never over yours" {
    unset NS_BOOTSTRAP_CA_BUNDLE SSL_CERT_FILE
    [[ "$(zprofile_tls)" == unset ]]
    mkdir -p "${TEST_HOME}/.config/ns-bootstrap"
    : > "${TEST_HOME}/.config/ns-bootstrap/ca-bundle.pem"
    [[ "$(zprofile_tls)" == "${TEST_HOME}/.config/ns-bootstrap/ca-bundle.pem" ]]
    [[ "$(SSL_CERT_FILE=/mine.pem zprofile_tls)" == /mine.pem ]]
}
