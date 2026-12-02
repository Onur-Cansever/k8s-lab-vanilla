#!/bin/bash
# kuber-setup.sh — cluster admin kullanicisi "kuber" (docs/09)
#   - useradd -m -G wheel, parola = kullanicinin adi (KUBER_PW ile asilabilir)
#   - sudoers NOPASSWD: kubeadm + kubectl (bileşenler systemd ile root calisir;
#     sadece kubeadm/kubectl operasyonlari kuber ile yurutulur)
#   - controller'da (/etc/kubernetes/admin.conf varsa): kubeconfig + /etc/kubernetes
#     sahipligi kuber'a devredilir; worker'larda kubeconfig adimi atlanir
# ENV: KUBER_USER (default kuber) | KUBER_PW (default = KUBER_USER)
# KULLANIM (driver): ./k8s-lab-install.sh kuber <ip...>
set -eu

: "${KUBER_USER:=kuber}"
: "${KUBER_PW:=$KUBER_USER}"

if id "$KUBER_USER" >/dev/null 2>&1; then
  echo "  kullanici mevcut: $KUBER_USER"
else
  useradd -m -G wheel "$KUBER_USER"
  echo "  kullanici olusturuldu: $KUBER_USER (wheel)"
fi
echo "$KUBER_USER:$KUBER_PW" | chpasswd

cat > "/etc/sudoers.d/$KUBER_USER" <<SUDOERS
$KUBER_USER ALL=(ALL) NOPASSWD: /usr/bin/kubeadm, /usr/bin/kubectl
SUDOERS
chmod 440 "/etc/sudoers.d/$KUBER_USER"
visudo -cf "/etc/sudoers.d/$KUBER_USER" >/dev/null

H=$(getent passwd "$KUBER_USER" | cut -d: -f6)
SRC=""
for c in /etc/kubernetes/admin.conf /etc/rancher/k3s/k3s.yaml; do
  [ -f "$c" ] && { SRC="$c"; break; }
done
if [ -n "$SRC" ]; then
  install -d -m 700 -o "$KUBER_USER" -g "$KUBER_USER" "$H/.kube"
  install -m 600 -o "$KUBER_USER" -g "$KUBER_USER" "$SRC" "$H/.kube/config"
  [ "$SRC" = /etc/kubernetes/admin.conf ] && chown -R "$KUBER_USER:$KUBER_USER" /etc/kubernetes
  KC=""
  command -v kubectl >/dev/null 2>&1 && KC="kubectl"
  [ -z "$KC" ] && [ -x /usr/local/bin/k3s ] && KC="/usr/local/bin/k3s kubectl"
  echo "  kubeconfig: $H/.kube/config (kaynak: $SRC)"
  if [ -n "$KC" ]; then
    runuser -u "$KUBER_USER" -- $KC get nodes --no-headers >/dev/null 2>&1 \
      && echo "  DOGRULAMA: kuber ile 'kubectl get nodes' calisir" \
      || { echo "  HATA: kuber kubectl calismadi"; exit 1; }
  fi
else
  echo "  worker: kubeconfig kaynagi yok, adim atlandi"
fi
echo "KUBER_OK $(hostname) $KUBER_USER"
