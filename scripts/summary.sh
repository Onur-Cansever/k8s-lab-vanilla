#!/bin/bash
# summary.sh — CONTROLLER'da kosar: kurulum sonu raporu, MARKDOWN (format: docs/10)
# ENV: CLUSTER_NAME (zorunlu) | NOTE (opsiyonel) | RANCHER_HOST (default rancher.lab)
# Driver kaydedip ekrana basar: ./k8s-lab-install.sh summary <cp_ip>  -> .md dosyasi
set -uo pipefail
CLUSTER_NAME="${CLUSTER_NAME:-lab}"
RANCHER_HOST="${RANCHER_HOST:-rancher.lab}"
CP=$(hostname -I | awk '{print $1}')
export KUBECONFIG=${KUBECONFIG:-/root/.kube/config}

VER=$(kubectl get --raw /version 2>/dev/null | grep -oP '"gitVersion":\s*"\K[^"]+' | head -1)
CILIUM=$(helm -n kube-system list 2>/dev/null | awk '/cilium/{print $NF}' | head -1)
CNI="cilium ${CILIUM:-?} (kube-proxy replacement)"
if kubectl get ns metallb-system >/dev/null 2>&1; then
  POOL=$(kubectl -n metallb-system get ipaddresspool -o jsonpath='{.items[0].spec.addresses[0]}' 2>/dev/null)
  LB="MetalLB pool: ${POOL:-?}"
else
  LB="NodePort (MetalLB kurulmadi)"
fi
CC=$(kubectl -n kube-system get cm kubeadm-config -o jsonpath='{.data.ClusterConfiguration}' 2>/dev/null)
PODCIDR=$(printf '%s' "$CC" | grep -oP 'podSubnet:\s*\K\S+' | head -1)
SVCCIDR=$(printf '%s' "$CC" | grep -oP 'serviceSubnet:\s*\K\S+' | head -1)
# Cilium varsayilan IPAM havuzu 10.0.0.0/8'dir; kubeadm podSubnet'tan farkliysa gercegini not et (27.11 dersi)
PODACT=$(kubectl get pods -A -o jsonpath='{range .items[*]}{.status.podIP}{"\n"}{end}' 2>/dev/null | grep -oP '^\d+\.\d+' | head -1)
PODNOTE=""
if [ -n "$PODACT" ] && [ "${PODCIDR%%.*}" != "${PODACT%%.*}" ]; then
  PODNOTE=" — Cilium IPAM gercek: ${PODACT}.0.0/16 (kubeadm podSubnet'tan bagimsiz)"
fi

if grep -q TEST_PASS /root/.rsh-remote-test.sh.log 2>/dev/null; then
  T="**TEST_PASS** — nginx 3→1→3 ölçek + dağılım kanıtı (log: \`/root/.rsh-remote-test.sh.log\`)"
elif [ -s /root/.rsh-remote-test.sh.log ]; then T="⚠ Dikkat: test logunda TEST_PASS yok — \`/root/.rsh-remote-test.sh.log\`"
else T="test koşulmadı"; fi

if id kuber >/dev/null 2>&1; then
  KH=$(getent passwd kuber | cut -d: -f6)
  KU="kuber / kuber — wheel + sudo NOPASSWD (kubeadm,kubectl); kubeconfig \`~kuber/.kube/config\` **$([ -s "$KH/.kube/config" ] && echo OK || echo YOK)**"
else KU="kuber yok — \`./k8s-lab-install.sh kuber <ip...>\` koşun"; fi

RURL="—"; RINFO="—"
if kubectl -n cattle-system get svc rancher >/dev/null 2>&1; then
  RNP=$(kubectl -n cattle-system get svc rancher -o jsonpath='{.spec.ports[0].nodePort}' 2>/dev/null)
  RPW=$(grep -oP 'BOOTSTRAP_PW=\K\S+' /root/rancher-pw.txt 2>/dev/null || echo "?")
  RHC=$(curl -sk -o /dev/null -w '%{http_code}' "https://$CP:${RNP:-30443}/healthz" --max-time 8 2>/dev/null || echo 000)
  RURL="https://$CP:${RNP:-30443}/"
  RINFO="admin / \`$RPW\` (healthz=$RHC, self-signed; hosts: \`$CP $RANCHER_HOST\`)"
fi

AURL="—"; ANOTE="—"
if kubectl -n argocd get svc argocd-server >/dev/null 2>&1; then
  ANP=$(kubectl -n argocd get svc argocd-server -o jsonpath='{.spec.ports[0].nodePort}' 2>/dev/null)
  ASCHEME=http
  curl -sk --max-time 4 "https://$CP:${ANP:-32080}/healthz" -o /dev/null 2>/dev/null && ASCHEME=https
  AHC=$(curl -k -o /dev/null -w '%{http_code}' "$ASCHEME://$CP:${ANP:-32080}/healthz" --max-time 8 2>/dev/null || echo 000)
  AURL="$ASCHEME://$CP:${ANP:-32080}/"
  ANOTE="admin / admin1 (healthz=$AHC; exec acik; values: \`~kuber/helm/argocd/values.yaml\`)"
fi

NTOT=$(kubectl get nodes --no-headers 2>/dev/null | wc -l)
NRDY=$(kubectl get nodes --no-headers 2>/dev/null | awk '$2=="Ready"' | wc -l)

echo "# Kurulum Özeti — $CLUSTER_NAME"
echo
echo "- **Tarih**: $(date '+%Y-%m-%d %H:%M:%S %z')"
echo "- **Dağıtım**: vanilla kubeadm ${VER:-?} · CNI: $CNI · LB: $LB"
echo "- **Ağ**: pod=\`${PODCIDR:-?}\`${PODNOTE} · service=\`${SVCCIDR:-?}\`"
echo "- **Test**: $T"
echo "- **Not**: ${NOTE:-—}"
echo
echo "## Nodelar ($NRDY/$NTOT Ready)"
echo
echo "| Node | IP | Rol | Durum | Sürüm |"
echo "|---|---|---|---|---|"
kubectl get nodes -o wide --no-headers 2>/dev/null | awk '{r="(worker)"; if (index($3,"control-plane")) r="control-plane"; printf "| %s | %s | %s | %s | %s |\n", $1, $6, r, $2, $5}'
echo
echo "## Servisler"
echo
echo "| Servis | Erişim | Tür | Not |"
echo "|---|---|---|---|"
echo "| kube-api | \`https://$CP:6443\` | — | kubectl buraya bağlanır |"
kubectl get svc -A --no-headers 2>/dev/null | awk -v ip="$CP" '$1!="cattle-system" && $1!="argocd" && ($3=="NodePort" || $3=="LoadBalancer") {
  p=$6; np=""; if (index(p,":")) { split(p,a,":"); np=a[2]; sub(/\/.*/,"",np) }
  ext=($5=="<none>"?ip:$5);
  printf "| %s | `http://%s:%s` | %s | %s/%s |\n", $2, ext, (np!=""?np:"80"), $3, $1, $2 }'
echo "| **Rancher UI** | \`$RURL\` | NodePort | $RINFO |"
[ "$AURL" != "—" ] && echo "| **ArgoCD UI** | \`$AURL\` | NodePort | $ANOTE |"
echo
echo "## Kullanıcılar"
echo
echo "- $KU"
echo
echo "<!-- OZET_BITI $CLUSTER_NAME -->"
