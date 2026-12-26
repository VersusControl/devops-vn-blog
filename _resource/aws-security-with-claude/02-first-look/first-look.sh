#!/bin/sh
# A first look at one AWS account and one Region. Read-only, except that it asks IAM to
# prepare a credential report, which changes nothing in the account.
# Run it once in each account and Region you use: ./first-look.sh
set -u

show() { printf '\n== %s\n' "$1"; }

# Runs an AWS command and keeps its answer in $out. If AWS refuses the question or the command
# fails, it says UNKNOWN instead of guessing.
ask() {
  if out=$(aws "$@" --output text 2>&1); then
    [ "$out" = "None" ] && out=""
    return 0
  fi
  case "$out" in
    *AccessDenied*|*UnauthorizedOperation*|*"not authorized"*)
      echo "UNKNOWN: this sign-in isn't allowed to ask" ;;
    *"not subscribed"*|*InvalidAccessException*)
      echo "OFF: not enabled in this Region" ;;
    *)
      echo "UNKNOWN: $(printf '%s' "$out" | tr '\n' ' ' | cut -c1-160)" ;;
  esac
  return 1
}

show "Which account and identity is this?"
aws sts get-caller-identity --query '[Account,Arn]' --output text || exit 1

show "Which load balancers are open to the internet, and is a WAF in front?"
if ask elbv2 describe-load-balancers \
  --query "LoadBalancers[?Scheme=='internet-facing'].[LoadBalancerArn,Type,LoadBalancerName]"; then
  if [ -z "$out" ]; then echo "none"; else
    printf '%s\n' "$out" | while read -r arn type name; do
      printf '%s: ' "$name"
      if [ "$type" != "application" ]; then echo "$type load balancer, AWS WAF can't be attached"
      elif ask wafv2 get-web-acl-for-resource --resource-arn "$arn" --query 'WebACL.Name'; then
        echo "${out:+WAF: }${out:-NO WAF}"
      fi
    done
  fi
fi

show "Which servers have a public address?"
if ask ec2 describe-instances --filters Name=instance-state-name,Values=running \
  --query 'Reservations[].Instances[?PublicIpAddress].[InstanceId,PublicIpAddress][]'; then
  echo "${out:-none}"
fi

show "Is anything watching for attacks? (GuardDuty)"
if ask guardduty list-detectors --query 'DetectorIds[0]'; then
  if [ -z "$out" ]; then echo "OFF: not enabled in this Region"
  elif ask guardduty get-detector --detector-id "$out" --query Status; then echo "$out"; fi
fi

show "Is there one place for security findings? (Security Hub CSPM)"
if ask securityhub describe-hub --query HubArn; then echo "ENABLED"; fi

show "Is anything checking who can reach our resources? (IAM Access Analyzer)"
if ask accessanalyzer list-analyzers --query 'analyzers[].name'; then
  echo "${out:-OFF: no analyzer in this Region}"
fi

show "Which access keys still work? (user, created, last used)"
if ask iam generate-credential-report --query State; then
  tries=0
  until report=$(aws iam get-credential-report --query Content --output text 2>/dev/null); do
    tries=$((tries + 1))
    if [ "$tries" -ge 10 ]; then echo "UNKNOWN: the report isn't ready, try again"; exit 0; fi
    sleep 2
  done
  printf '%s' "$report" | base64 -d | awk -F, '
    NR > 1 && $9  == "true" { print $1, $10, $11; found = 1 }
    NR > 1 && $14 == "true" { print $1, $15, $16; found = 1 }
    END { if (!found) print "none" }'
fi
