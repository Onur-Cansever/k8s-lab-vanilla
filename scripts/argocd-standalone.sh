#!/bin/bash
# argocd-standalone.sh — CP/SERVER'da root ile kosar: ArgoCD'yi RESMI Helm chart'i ile kurar.
# Sabit lab degerleri (02.12.2026 kullanici istegi — HER KURULUMDA VARSAYILAN):
#   - NodePort 32080          -> UI: https://<node-ip>:32080 (self-signed)
#   - configs.cm.exec.enabled: true          (UI'dan pod terminali)
#   - configs.rbac.policy.csv: p, role:admin, exec, create, */*, allow
#   - admin parolasi admin1 (bcrypt hash asagida), enforced
# values.yaml -> /home/kuber/helm/argocd/values.yaml (kuber okur; kontrol icin)
# ENV override: ARGO_NODEPORT | ARGO_ADMIN_PW_HASH | ARGO_CHART_VER | ARGO_HELM
# (k3s: ARGO_HELM="k3s helm" + KUBECONFIG=/etc/rancher/k3s/k3s.yaml)
set -uo pipefail
NS=argocd
PW_DEFAULT='$2a$10$bKXUkYvkBRbpwPrSywohVOaX2QoRN1YzzQvqSfPDb8.MWxvyMztV2'   # admin1
NP="${ARGO_NODEPORT:-32080}"
PWH="${ARGO_ADMIN_PW_HASH:-$PW_DEFAULT}"
CHART_VER="${ARGO_CHART_VER:-10.20.2}"
HELM="${ARGO_HELM:-helm}"
K="${KUBE_BIN:-kubectl}"
[ -n "${KUBECONFIG_ARGS:-}" ] && K="$K $KUBECONFIG_ARGS"
CP=$(hostname -I | awk '{print $1}')
VALUES=/home/kuber/helm/argocd/values.yaml

echo "[1/6] helm CLI"
if ! command -v "${HELM%%[[:space:]]*}" >/dev/null 2>&1 && [ "$HELM" = "helm" ]; then
  HV=$(curl -s https://get.helm.sh/helm-latest-version)
  curl -fsSL -o /tmp/helm.tgz "https://get.helm.sh/helm-${HV}-linux-amd64.tar.gz"
  tar -xzf /tmp/helm.tgz -C /tmp
  install -m 0755 /tmp/linux-amd64/helm /usr/local/bin/helm
fi
$HELM version --short | head -1

echo "[2/6] values.yaml -> $VALUES"
mkdir -p "$(dirname "$VALUES")"
cat > "$VALUES" <<EOF
# ArgoCD lab degerleri — k8s-lab standart (02.12.2026)
# UI: https://<node-ip>:$NP  (admin/admin1, self-signed cert)
server:
  service:
    type: NodePort
    nodePortHttp: $NP    # chart 10.x DUZ anahtar (nodePortHttp/nodePortHttps); default 30080/30443
    nodePortHttps: null  # rastgele ver — ayni svc'de iki port ayni nodePort ALAMAZ; insecure=true ile http gercek semadir

configs:
  params:
    server.insecure: true   # TLS'i argocd-server icinde kapatir -> temiz http NodePort
  cm:
    # UI'dan pod terminali (exec) — argo-cd docs/operator-manual/rbac#exec-resource
    exec.enabled: true
  rbac:
    # exec yetkisi role:admin'e (admin kullanicisi role:admin'dir)
    policy.csv: |
      p, role:admin, exec, create, */*, allow
  secret:
    # admin1 -> htpasswd -nbBC 10 "" admin1 | tr -d ':\n' | sed 's/\$2y/\$2a/'
    argocdServerAdminPassword: "$PWH"
    argocdServerAdminPasswordEnforced: true
EOF
id kuber >/dev/null 2>&1 && chown kuber:kuber "$(dirname "$VALUES")" "$VALUES" 2>/dev/null
chmod 644 "$VALUES"

echo "[3/6] helm upgrade --install argo/argo-cd $CHART_VER"
$HELM repo add argo https://argoproj.github.io/argo-helm >/dev/null 2>&1 || true
$HELM repo update >/dev/null 2>&1
if $HELM -n "$NS" status argocd >/dev/null 2>&1; then
  ST=$($HELM -n "$NS" status argocd 2>/dev/null | grep -oP 'STATUS: \K\S+' | head -1)
  if [ "$ST" != "deployed" ]; then
    echo "  basarisiz release temizleniyor (STATUS=$ST)"
    $HELM -n "$NS" uninstall argocd --wait || true
  fi
fi
$HELM -n "$NS" upgrade --install argocd argo/argo-cd --version "$CHART_VER" \
  -f "$VALUES" -n "$NS" --create-namespace --wait --timeout 15m || { echo "HATA: helm install"; exit 1; }

echo "[4/6] ayarlar yerinde mi"
"$K" -n "$NS" get cm argocd-cm -o yaml | grep -E '"exec\.enabled"|exec\.enabled' >/dev/null \
  || { echo "HATA: exec.enabled argocd-cm'de yok"; exit 1; }
"$K" -n "$NS" get cm argocd-rbac-cm -o yaml | grep -F "exec, create" >/dev/null \
  || { echo "HATA: rbac exec politikasi argocd-rbac-cm'de yok"; exit 1; }
SVC=$("$K" -n "$NS" get svc argocd-server -o jsonpath='{.spec.type} {range .spec.ports[*]}{.nodePort} {end}')
echo "  svc: $SVC"
echo "$SVC" | grep -q "NodePort.*$NP" || { echo "HATA: NodePort $NP degil"; exit 1; }

echo "[5/6] UI saglik + admin/admin1 giris testi"
URL_SCHEME=http; URL_PORT=$NP
if curl -sk --max-time 5 "https://$CP:$NP/" -o /dev/null 2>/dev/null; then URL_SCHEME=https; fi
CODE=$(curl -s -k -o /dev/null -w '%{http_code}' "$URL_SCHEME://$CP:$NP/healthz" --max-time 10)
[ "$CODE" = "200" ] || CODE=$(curl -sk -o /dev/null -w '%{http_code}' "https://$CP:$NP/healthz" --max-time 10; )
login_try() { curl -sk -X POST "$URL_SCHEME://$CP:$NP/api/v1/session" -H 'Content-Type: application/json' \
  -d "{\"username\":\"admin\",\"password\": \"$(echo YWRtaW4x|base64 -d)\"}" --max-time 20; }
# Sabir dongusu: yeni pod'da session servisi ~1-3 dk icinde hash'i kabul ediyor
LOGIN=""; T0=$(date +%s)
while :; do
  LOGIN=$(login_try)
  echo "$LOGIN" | grep -q '"token"' && break
  [ $(( $(date +%s) - T0 )) -ge 180 ] && break
  sleep 15
done
if ! echo "$LOGIN" | grep -q '"token"'; then
  echo "  login yok -> argocd-server restart (secret reload) + 3x20sn retry"
  "$K" -n "$NS" rollout restart deploy/argocd-server >/dev/null
  "$K" -n "$NS" rollout status deploy/argocd-server --timeout=180s >/dev/null
  for i in 1 2 3; do sleep 20; LOGIN=$(login_try); echo "$LOGIN" | grep -q '"token"' && break; done
fi
[ "$CODE" = "200" ] || { echo "HATA: healthz=$CODE"; exit 1; }
echo "$LOGIN" | grep -q '"token"' || { echo "HATA: admin/admin1 login basarisiz"; exit 1; }

echo "[6/6] podlar"
"$K" -n "$NS" get pods --no-headers | awk '{print "  " $1 " " $2 " " $3}'
echo "UI: $URL_SCHEME://$CP:$NP/  (admin/admin1$([ "$URL_SCHEME" = https ] && echo ', self-signed'))"
echo "values: $VALUES"
echo "ARGOCD_STANDALONE_DONE"
