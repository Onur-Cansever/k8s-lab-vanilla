#!/bin/bash
# rancher-standalone.sh — Rancher'i kendi cluster'inin UZERINDE, NodePort ile kurar
# (Meta-cluster kurali bu lab'de bilincli gevsetildi: her cluster'in kendi Rancher'i.)
# ENV: CP_IP (zorunlu — kontrol node IP'si, SAN + erisim adresi)
#      RANCHER_HOST (default rancher.lab — UI'da kullanilacak hostname)
#      NODEPORT (default 30443)
# Erisim: https://<CP_IP>:<NODEPORT>/  + hosts kaydina RANCHER_HOST eklenebilir
# Bootstrap parolasi: /root/rancher-pw.txt (admin kullanicisi, ilk login'de degistirilir)
set -euo pipefail
CP_IP="${CP_IP:?CP_IP env gerekli}"
RANCHER_HOST="${RANCHER_HOST:-rancher.lab}"
NODEPORT="${NODEPORT:-30443}"

kubectl get nodes 2>/dev/null | grep -q Ready || { echo "K8S_NOT_READY"; exit 1; }
TAINT=node-role.kubernetes.io/control-plane

echo "[1/5] self-signed CA + ingress cert (SAN: $RANCHER_HOST + $CP_IP)"
kubectl create namespace cattle-system 2>/dev/null || true
cd /tmp
if [ ! -s tls.crt ]; then
  openssl req -x509 -nodes -days 3650 -newkey rsa:2048 -keyout tls.key -out tls.crt \
    -subj "/CN=$RANCHER_HOST" -addext "subjectAltName=DNS:$RANCHER_HOST,DNS:rancher,DNS:rancher.cattle.io,IP:$CP_IP"
fi
kubectl -n cattle-system create secret generic tls-ca --from-file=cacerts.pem=/tmp/tls.crt \
  --dry-run=client -o yaml | kubectl apply -f - >/dev/null
kubectl -n cattle-system create secret tls tls-rancher-ingress --cert=/tmp/tls.crt --key=/tmp/tls.key \
  --dry-run=client -o yaml | kubectl apply -f - >/dev/null

echo "[2/5] cert-manager (Rancher 2.7+ sarti)"
if ! kubectl get crd certificates.cert-manager.io >/dev/null 2>&1; then
  kubectl apply -f https://github.com/cert-manager/cert-manager/releases/download/v1.16.2/cert-manager.yaml
  kubectl -n cert-manager patch deploy cert-manager --type=merge \
    -p "{\"spec\":{\"template\":{\"spec\":{\"tolerations\":[{\"key\":\"$TAINT\",\"operator\":\"Exists\"}]}}}}" || true
  kubectl -n cert-manager patch deploy cert-manager-webhook --type=merge \
    -p "{\"spec\":{\"template\":{\"spec\":{\"tolerations\":[{\"key\":\"$TAINT\",\"operator\":\"Exists\"}]}}}}" || true
  kubectl -n cert-manager patch deploy cert-manager-cainjector --type=merge \
    -p "{\"spec\":{\"template\":{\"spec\":{\"tolerations\":[{\"key\":\"$TAINT\",\"operator\":\"Exists\"}]}}}}" || true
fi
for i in $(seq 1 36); do
  R=$(kubectl -n cert-manager get deploy -o jsonpath='{range .items[*]}{.status.availableReplicas}{"\n"}{end}' 2>/dev/null | grep -c "^[1-9]" || true)
  [ "${R:-0}" -ge 3 ] && { echo "  cert-manager OK"; break; }
  sleep 10
done

echo "[3/5] Rancher helm install (NodePort senaryosu: ingress kapali, control-plane toleration'li)"
helm repo add rancher-latest https://releases.rancher.com/server-charts/latest >/dev/null 2>&1 || true
helm repo update >/dev/null 2>&1
if ! helm status rancher -n cattle-system >/dev/null 2>&1; then
  RAW=$(openssl rand -base64 48)
  PW=$(printf '%s' "$RAW" | tr -dc 'A-Za-z0-9'); PW=${PW:0:24}
  echo "BOOTSTRAP_PW=$PW" > /root/rancher-pw.txt; chmod 600 /root/rancher-pw.txt
else
  ST=$(helm -n cattle-system status rancher 2>/dev/null | grep -oP 'STATUS: \K\S+' | head -1)
  if [ "$ST" != deployed ]; then
    echo "  basarisiz eski release temizleniyor (STATUS=$ST)"
    helm -n cattle-system uninstall rancher --wait 2>/dev/null || true
  fi
  PW=$(grep -oP 'BOOTSTRAP_PW=\K\S+' /root/rancher-pw.txt)
  echo "  mevcut kurulum — bootstrap pw korundu"
fi
helm install rancher rancher-latest/rancher -n cattle-system \
  --set hostname="$RANCHER_HOST" \
  --set ingress.enabled=false \
  --set ingress.tls.source=secret \
  --set privateCA=true \
  --set bootstrapPassword="$PW" \
  --set replicas=1 \
  --set "tolerations[0].key=$TAINT" --set "tolerations[0].operator=Exists" \
  --set "jobTolerations[0].key=$TAINT" --set "jobTolerations[0].operator=Exists" \
  --set-string "extraEnv[0].name=CATTLE_PIPEDRIVER_SEARCH" --set-string "extraEnv[0].value=false" \
  --timeout 9m 2>&1 | tail -3 || { echo "helm install basarisiz (mevcut olabilir)"; }

# webhook yarisi onlemi (rancher-install.sh'dan devralinan desen)
kubectl -n cattle-system scale deploy rancher --replicas=0 2>/dev/null || true
kubectl -n cattle-system rollout status deploy/rancher-webhook --timeout=6m 2>/dev/null \
  || { kubectl -n cattle-system patch deploy rancher-webhook --type=merge \
       -p "{\"spec\":{\"template\":{\"spec\":{\"tolerations\":[{\"key\":\"$TAINT\",\"operator\":\"Exists\"}]}}}}" 2>/dev/null || true
         sleep 60; }
kubectl -n cattle-system scale deploy rancher --replicas=1 2>/dev/null || true

echo "[4/5] rancher servisini NodePort $NODEPORT yap"
kubectl -n cattle-system get svc rancher >/dev/null || { echo "  svc/rancher yok"; exit 1; }
kubectl -n cattle-system patch svc rancher --type=merge \
  -p "{\"spec\":{\"type\":\"NodePort\",\"ports\":[{\"name\":\"https\",\"port\":443,\"targetPort\":443,\"nodePort\":$NODEPORT}]}}" >/dev/null
kubectl -n cattle-system rollout status deploy/rancher --timeout=9m 2>&1 | tail -1

echo "[5/5] kontrol"
CODE=""
for i in $(seq 1 36); do
  CODE=$(curl -sk -o /dev/null -w "%{http_code}" "https://$CP_IP:$NODEPORT/healthz" 2>/dev/null || true)
  [ "$CODE" = "200" ] && break
  sleep 10
done
kubectl -n cattle-system get pods 2>/dev/null | grep -v helm-operation | head -8
echo "UI=https://$CP_IP:$NODEPORT/ (hosts: $CP_IP $RANCHER_HOST opsiyonel)"
echo "login=admin pw=$(cat /root/rancher-pw.txt | sed 's/BOOTSTRAP_PW=//')"
[ "$CODE" = "200" ] && { echo "RANCHER_STANDALONE_DONE"; exit 0; } || { echo "RANCHER_KISMEN (healthz=$CODE) — pod'lara bakin"; exit 1; }
