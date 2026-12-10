#!/usr/bin/env bash
# CA bundle for a Mac behind a TLS-inspecting proxy, which re-signs HTTPS with
# a CA that only the macOS keychain trusts. Tools that ask macOS (curl, git, gh,
# Homebrew, Go programs) accept the proxy's certificates; tools with their own
# CA list (Python and uv, Java, Linux containers and VMs) reject them.
#
#   update-ca-bundle   write the CAs this Mac trusts for TLS to one PEM file
#                      (and a PKCS12 truststore for Java, where a JDK is
#                      installed). Once the file exists, .zprofile points
#                      SSL_CERT_FILE at it and the push scanners' containers
#                      get it. Rerun after IT changes certificates; delete the
#                      file to stop using it.
#   podman-trust-cas   add the bundle to a Podman machine's trust store, so
#                      it can pull images through the proxy. Rerun after
#                      podman machine init.

_ns_ca_bundle() {
  echo "${NS_BOOTSTRAP_CA_BUNDLE:-${HOME}/.config/ns-bootstrap/ca-bundle.pem}"
}

update-ca-bundle() {
  local out work f fp policy n_anchor=0 n_inter=0 jh
  [[ -n "${ZSH_VERSION:-}" ]] && setopt local_options null_glob
  out="$(_ns_ca_bundle)"
  work="$(mktemp -d)" || return 1
  mkdir -p "$(dirname "$out")" "${work}/all" "${work}/cas"

  # Every certificate in Apple's root store (r-*) and the System keychain,
  # where IT adds its own (s-*), one per file.
  _ns_split_certs() {   # PREFIX < PEM
    awk -v d="${work}/all" -v p="$1" '
      /-----BEGIN CERTIFICATE-----/ { n++; f = sprintf("%s/%s-%05d.pem", d, p, n) }
      f { print > f }
      /-----END CERTIFICATE-----/ { close(f); f = "" }'
  }
  security find-certificate -a -p /System/Library/Keychains/SystemRootCertificates.keychain | _ns_split_certs r
  security find-certificate -a -p /Library/Keychains/System.keychain | _ns_split_certs s
  unset -f _ns_split_certs

  # Trust anchors: self-signed certificates macOS itself trusts (-l lets the
  # certificate checked be a CA), so trust IT has added or withdrawn counts.
  # Apple's roots are checked with the basic policy, since the ssl policy
  # also wants Certificate Transparency proofs only a server certificate
  # has; the System keychain's with the ssl policy, which leaves out CAs
  # trusted only for other uses, such as device management.
  : > "${work}/anchors.pem"
  : > "${work}/seen"
  for f in "${work}"/all/*.pem; do
    [[ -e "$f" ]] || continue
    fp="$(openssl x509 -in "$f" -noout -fingerprint -sha256 2>/dev/null)" || continue
    grep -qxF "$fp" "${work}/seen" && continue
    echo "$fp" >> "${work}/seen"
    if [[ "$(openssl x509 -in "$f" -noout -subject_hash)" == "$(openssl x509 -in "$f" -noout -issuer_hash)" ]]; then
      policy=ssl
      [[ "$(basename "$f")" == r-* ]] && policy=basic
      if security verify-cert -c "$f" -p "$policy" -L -l -q >/dev/null 2>&1; then
        cat "$f" >> "${work}/anchors.pem"
        n_anchor=$((n_anchor + 1))
      fi
    elif openssl x509 -in "$f" -noout -text 2>/dev/null | grep -q 'CA:TRUE'; then
      cp "$f" "${work}/cas/"
    fi
  done

  # Intermediate CAs that chain to an anchor. A proxy often sends its chain
  # without them, and OpenSSL, unlike macOS, won't look them up.
  : > "${work}/cas.pem"
  for f in "${work}"/cas/*.pem; do
    [[ -e "$f" ]] && cat "$f" >> "${work}/cas.pem"
  done
  cp "${work}/anchors.pem" "${work}/bundle.pem"
  for f in "${work}"/cas/*.pem; do
    [[ -e "$f" ]] || continue
    if openssl verify -CAfile "${work}/anchors.pem" -untrusted "${work}/cas.pem" "$f" >/dev/null 2>&1; then
      cat "$f" >> "${work}/bundle.pem"
      n_inter=$((n_inter + 1))
    fi
  done

  if [[ "$n_anchor" -eq 0 ]]; then
    echo "update-ca-bundle: found no trusted CAs; leaving ${out} as it was" >&2
    rm -rf "$work"
    return 1
  fi
  chmod 644 "${work}/bundle.pem"
  mv -f "${work}/bundle.pem" "$out"
  echo "Wrote ${out}: ${n_anchor} trust anchors and ${n_inter} intermediate CAs."

  # Java has its own CA list, and its KeychainStore types don't read the trust
  # IT adds, so it gets the same certificates as a PKCS12 truststore.
  if jh="$(/usr/libexec/java_home 2>/dev/null)" && [[ -x "${jh}/bin/java" ]]; then
    cat > "${work}/Truststore.java" <<'EOF'
import java.io.*; import java.security.KeyStore; import java.security.cert.*;
public class Truststore { public static void main(String[] a) throws Exception {
  KeyStore ks = KeyStore.getInstance("PKCS12"); ks.load(null, null); int i = 0;
  try (InputStream in = new FileInputStream(a[0])) {
    for (Certificate c : CertificateFactory.getInstance("X.509").generateCertificates(in))
      ks.setCertificateEntry("ca" + i++, c); }
  try (OutputStream out = new FileOutputStream(a[1])) { ks.store(out, "changeit".toCharArray()); } } }
EOF
    if "${jh}/bin/java" "${work}/Truststore.java" "$out" "${work}/bundle.p12" 2>/dev/null; then
      chmod 644 "${work}/bundle.p12"
      mv -f "${work}/bundle.p12" "${out%.pem}.p12"
      echo "Wrote ${out%.pem}.p12 for Java. Gradle reads it from ~/.gradle/gradle.properties:"
      echo "  systemProp.javax.net.ssl.trustStore=${out%.pem}.p12"
      echo "  systemProp.javax.net.ssl.trustStoreType=PKCS12"
      echo "  systemProp.javax.net.ssl.trustStorePassword=changeit"
    else
      echo "update-ca-bundle: could not write the Java truststore" >&2
    fi
  fi
  rm -rf "$work"
  [[ "${SSL_CERT_FILE:-}" == "$out" ]] || echo "Open a new login shell to point SSL_CERT_FILE at it."
}

podman-trust-cas() {   # [machine]
  local bundle
  bundle="$(_ns_ca_bundle)"
  if [[ ! -f "$bundle" ]]; then
    echo "podman-trust-cas: no CA bundle at ${bundle}; run update-ca-bundle first" >&2
    return 1
  fi
  podman machine ssh ${1:+"$1"} -- \
    'sudo tee /etc/pki/ca-trust/source/anchors/ns-bootstrap-ca-bundle.pem >/dev/null && sudo update-ca-trust' \
    < "$bundle" || return
  echo "Podman machine ${1:-(default)} now trusts ${bundle}."
}
