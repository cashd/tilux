#!/bin/sh
# Sets up a Developer ID certificate on this Mac and hands it to GitHub. Nothing secret is printed.
#   scripts/signing-setup.sh request                 makes a private key and a request file for Apple
#   scripts/signing-setup.sh install FILE.cer        puts Apple's certificate in the login keychain
#   scripts/signing-setup.sh github OWNER/REPO AuthKey_ID.p8 ISSUER_ID
#                                                    saves the certificate and notary key as GitHub secrets
#   scripts/signing-setup.sh profile FILE.provisionprofile [OWNER/REPO]
#                                                    uses Apple's profile here, and saves it as a GitHub secret
set -eu
umask 077
dir="$HOME/.config/developer-id"
key="$dir/key.pem"
request="$dir/developer-id.certSigningRequest"
p12="$dir/developer-id.p12"
password="$dir/password"
# macOS's own openssl writes a .p12 that the keychain can read. Newer ones from Homebrew may not.
ssl=/usr/bin/openssl

# Only version tags reach the secrets, and each release waits for approval by whoever runs this. The
# request names both rules, so that running it again cannot drop one.
protect() {
    reviewer=$(gh api user --jq .id) || return 1
    gh api -X PUT "repos/$1/environments/release" \
        -F 'reviewers[][type]=User' -F "reviewers[][id]=$reviewer" \
        -F 'deployment_branch_policy[protected_branches]=false' \
        -F 'deployment_branch_policy[custom_branch_policies]=true' > /dev/null || return 1
    policies="repos/$1/environments/release/deployment-branch-policies"
    names=$(gh api "$policies" --jq '.branch_policies[].name') || return 1
    echo "$names" | grep -qxF 'v*' || gh api -X POST "$policies" -f name='v*' -f type=tag > /dev/null
}

case "${1:-}" in
request)
    mkdir -p "$dir"
    [ -e "$key" ] || $ssl genrsa -out "$key" 2048 2> /dev/null
    $ssl req -new -key "$key" -subj "/CN=Developer ID" -out "$request"
    echo "Upload this file to Apple: $request"
    ;;
install)
    cer=$2
    [ -e "$key" ] || { echo "No private key here. Run '$0 request' first." >&2; exit 1; }
    $ssl x509 -inform DER -in "$cer" -out "$dir/certificate.pem"
    [ "$($ssl x509 -in "$dir/certificate.pem" -noout -pubkey)" = "$($ssl rsa -in "$key" -pubout 2> /dev/null)" ] ||
        { echo "This certificate was made from a different request." >&2; exit 1; }
    $ssl x509 -in "$dir/certificate.pem" -noout -subject | grep -q "Developer ID Application" ||
        { echo "This is not a Developer ID Application certificate." >&2; exit 1; }
    # Apple's intermediate certificate comes with Xcode, but not with the Command Line Tools.
    curl -fsSL https://www.apple.com/certificateauthority/DeveloperIDG2CA.cer -o "$dir/intermediate.cer"
    $ssl x509 -inform DER -in "$dir/intermediate.cer" -out "$dir/intermediate.pem"
    $ssl rand -hex 24 > "$password"
    $ssl pkcs12 -export -inkey "$key" -in "$dir/certificate.pem" -certfile "$dir/intermediate.pem" \
        -name "Developer ID Application" -out "$p12" -passout "file:$password"
    security import "$p12" -k "$HOME/Library/Keychains/login.keychain-db" -P "$(cat "$password")" -T /usr/bin/codesign
    security find-identity -v -p codesigning
    ;;
github)
    repo=$2 p8=$3 issuer=$4
    id=$(basename "$p8" .p8)
    id=${id#AuthKey_}
    [ -e "$p12" ] || { echo "Run '$0 install FILE.cer' first." >&2; exit 1; }
    # With a release environment, only version tags can read the secrets. GitHub Free has environments
    # only in public repositories, so elsewhere they become ordinary repository secrets.
    if protect "$repo"; then
        set -- --repo "$repo" --env release
    else
        echo "No protected environment here, so any workflow in $repo can read the secrets. Run this again once the repository is public."
        set -- --repo "$repo"
    fi
    base64 -i "$p12" | gh secret set SIGNING_CERTIFICATE "$@"
    tr -d '\n' < "$password" | gh secret set SIGNING_CERTIFICATE_PASSWORD "$@"
    gh secret set NOTARY_KEY "$@" < "$p8"
    printf %s "$id" | gh secret set NOTARY_KEY_ID "$@"
    printf %s "$issuer" | gh secret set NOTARY_ISSUER_ID "$@"
    echo "Done. Back up $p12 and $password in a password manager, then delete $dir and $p8."
    ;;
profile)
    security cms -D -i "$2" > /dev/null
    mkdir -p "$HOME/.config/provisioning"
    cp "$2" "$HOME/.config/provisioning/Tilux.provisionprofile"
    [ -z "${3:-}" ] || base64 -i "$2" | gh secret set PROVISIONING_PROFILE --repo "$3" --env release
    echo "Done. The next build can send crash reports."
    ;;
*)
    sed -n '2,8s/^# \{0,1\}//p' "$0"
    exit 1
    ;;
esac
