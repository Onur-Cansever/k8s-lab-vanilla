#!/bin/bash
# shell-setup.sh — SON ADIM: kubectl/k3s kabuk konforu
#   k   = kubectl (tab tamalamali)        ka  = kubectl (aynisi, alias sevene)
#   kaz = kubectl -n <ns>                 + kubeadm/helm tab tamalamasi
# kubectl paketi yoksa otomatik "k3s kubectl" tabanina duser.
#
# KULLANIM (node'da root):
#   ./shell-setup.sh                      # root + (varsa) kuber
#   USERS="root kuber admin" ./shell-setup.sh
#   KUBECFG=/yol/admin.conf ./shell-setup.sh    # kubeconfig kaynagini elle ver
#
# Yaptigi:
#   1) /etc/profile.d/k8s-shell.sh   (alias/function + tab tamalamasi, sistem geneli)
#   2) her hedef kullanicida ~/.kube/config yoksa kubeconfig'i tamamlar
#      (kaynak sirasi: $KUBECFG, /etc/kubernetes/admin.conf, /etc/rancher/k3s/k3s.yaml)
# Idempotentir — istenilen kadar kosulabilir.
#
# GERI ALMA:  rm -f /etc/profile.d/k8s-shell.sh   (kubeconfig'e dokunmaz)
set -u

PROFILE=/etc/profile.d/k8s-shell.sh
ME=$(id -un)

# ---------------------------------------------------------------- 1) komut tabani
if command -v kubectl >/dev/null 2>&1; then BASE=kubectl
elif command -v k3s   >/dev/null 2>&1; then BASE="k3s kubectl"
else echo "HATA: kubectl veya k3s bulunamadi — once kurulumu tamamla"; exit 1; fi
echo "kubectl tabani: $BASE"

# ---------------------------------------------------------------- 2) hedef kullanicilar
if [ -n "${USERS:-}" ]; then
  USERS="$USERS"
elif [ "$ME" = root ]; then
  USERS="root"; id kuber >/dev/null 2>&1 && USERS="$USERS kuber"
else
  USERS="$ME"
fi
echo "hedef kullanicilar: $USERS"

# kullaniciyi temsil et: runas <user> <komut-string>
runas() { local u=$1; shift
  if [ "$u" = root ]; then bash -lc "$*"
  else su - "$u" -c "$*"; fi
}

# ---------------------------------------------------------------- 3) kubeconfig
for u in $USERS; do
  H=$(getent passwd "$u" | cut -d: -f6)
  [ -d "$H" ] || { echo "UYARI: $u ev dizini yok — atlandi"; continue; }
  if runas "$u" 'test -f "$HOME/.kube/config"' ; then
    echo "  $u: kubeconfig zaten var"
  else
    SRC=""
    for c in "${KUBECFG:-}" /etc/kubernetes/admin.conf /etc/rancher/k3s/k3s.yaml; do
      [ -n "$c" ] && [ -f "$c" ] && { SRC="$c"; break; }
    done
    if [ -z "$SRC" ]; then
      echo "  UYARI: $u icin kubeconfig kaynagi yok (KUBECFG verin) — alias yine de calisacak"
      continue
    fi
    if [ "$u" = root ]; then
      install -d -m 700 "$H/.kube" && install -m 600 "$SRC" "$H/.kube/config"
    else
      U=$(id -un "$u"); G=$(id -gn "$u")
      install -d -m 700 -o "$U" -g "$G" "$H/.kube" \
        && install -m 600 -o "$U" -g "$G" "$SRC" "$H/.kube/config" || {
        echo "  UYARI: $u kubeconfig kopyalanamadi"; continue; }
    fi
    echo "  $u: kubeconfig tamamlandi (kaynak: $SRC)"
  fi
done

# ---------------------------------------------------------------- 4) profil dosyasi
cat > "$PROFILE.tmp" <<'PROFILE_EOF'
# k8s-shell.sh — k8s-lab kabuk konforu (shell-setup.sh uretir, elle duzenlemeyin)
#   k   = kubectl (tab tamalamali)      ka  = kubectl (alias tarzi)
#   kaz = kubectl -n <ns>               kubeadm/helm tamalamasi (varsa)
# Kubectl paketi yoksa k3s'in gomulu kubectl'u kullanilir. Geri alma: bu dosyayi silin.
case "${BASH_VERSION:-}" in "") return 0 2>/dev/null || exit 0 ;; esac
export K8S_SHELL_SETUP=1

# kubectl tabanini coz
if command -v kubectl >/dev/null 2>&1; then __K8S_CMD=kubectl
elif command -v k3s   >/dev/null 2>&1; then __K8S_CMD="k3s kubectl"
else return 0 2>/dev/null || exit 0; fi

# bash-completion kutuphanesi (command tabanli tamalamalar icin; RHEL8: profile.d'dan yuklu gelir)
if [ -z "${BASH_COMPLETION_VERSINFO:-}" ]; then
  for __f in /usr/share/bash-completion/bash_completion /etc/bash_completion; do
    [ -r "$__f" ] && { . "$__f"; break; }
  done
fi

# komutun kendisi icin tamalama yukle (yuklu degilse)
_k8s_load_comp() {
  local c=$1 gen=$2
  complete -p "$c" 2>/dev/null | grep -qF "$gen" || . <($gen 2>/dev/null)
}
_k8s_load_comp kubectl "$__K8S_CMD completion bash"
command -v kubeadm >/dev/null 2>&1 && _k8s_load_comp kubeadm "kubeadm completion bash"
command -v helm    >/dev/null 2>&1 && _k8s_load_comp helm    "helm completion bash"
unset -f _k8s_load_comp 2>/dev/null

# kaz icin namespace adaylari
__k8s_ns() {
  local cur="${COMP_WORDS[COMP_CWORD]}"
  COMPREPLY=($(compgen -W "$($__K8S_CMD get ns -o name 2>/dev/null | sed 's|^namespace/||')" -- "$cur"))
}

# kubectl __complete gecidi: "$@" = kubectl sonrasi kelimeler (son kelime yarim parca)
__k8s_core() {
  local cword=$COMP_CWORD out
  out=$(COMP_CWORD=$((cword - 1)) COMP_POINT="$COMP_POINT" COMLINE="$COMP_LINE" COMP_KEY="$COMP_KEY" \
        $__K8S_CMD __complete "$@" 2>/dev/null | sed '/^:/d; s/\t.*//')
  local IFS=$'\n'
  COMPREPLY=($(compgen -W "$out" -- "${COMP_WORDS[cword]}"))
}

# k/ka tamalamasi (-F cagrisinin $1/$2/$3 argumanlari yok sayilir)
__k8s_kc() {
  local -a words=()
  local i
  for ((i=1; i<COMP_CWORD; i++)); do words+=("${COMP_WORDS[i]}"); done
  __k8s_core "${words[@]}" "${COMP_WORDS[COMP_CWORD]}"
}

# kaz tamalamasi: 2. kelime = ns adaylari, sonrasi normal kubectl tamalamasi (-n eklenir)
__k8s_kaz() {
  if [ "$COMP_CWORD" -le 2 ]; then __k8s_ns; return; fi
  local -a words=(-n)
  local i
  for ((i=1; i<COMP_CWORD; i++)); do words+=("${COMP_WORDS[i]}"); done
  __k8s_core "${words[@]}" "${COMP_WORDS[COMP_CWORD]}"
}

# komut fonksiyonlari (bos argümanda kubectl yardimi gösterir)
k()  { if [ "$#" -eq 0 ]; then $__K8S_CMD help; else $__K8S_CMD "$@"; fi; }
ka() { if [ "$#" -eq 0 ]; then $__K8S_CMD help; else $__K8S_CMD "$@"; fi; }
kaz(){ $__K8S_CMD -n "$@"; }

# tamalamalari bagla (kubectl'in kendi tamalamasi varsa onu kullan, yoksa __complete gecidi)
if declare -f __start_kubectl >/dev/null 2>&1 && declare -f _init_completion >/dev/null 2>&1; then
  complete -F __start_kubectl k  2>/dev/null
  complete -F __start_kubectl ka 2>/dev/null
else
  complete -F __k8s_kc k  2>/dev/null
  complete -F __k8s_kc ka 2>/dev/null
fi
complete -F __k8s_kaz kaz 2>/dev/null
PROFILE_EOF

mv "$PROFILE.tmp" "$PROFILE"
chmod 644 "$PROFILE"
echo "yazildi: $PROFILE"

# ---------------------------------------------------------------- 5) dogrulama
fail=0
for u in $USERS; do
  echo "--- dogrulama ($u):"
  runas "$u" '
    declare -f k >/dev/null   && echo "  k fonksiyonu      : OK" || { echo "  k fonksiyonu      : YOK"; exit 1; }
    complete -p k 2>/dev/null | grep -q . && echo "  k tab tamalamasi  : OK" || { echo "  k tab tamalamasi  : YOK"; exit 1; }
    declare -f kaz >/dev/null && echo "  kaz fonksiyonu    : OK" || echo "  kaz fonksiyonu    : YOK"
    # canli tamalama ornegi: "k get no" -> nodes
    out=$($__K8S_CMD __complete get no "" 2>/dev/null | sed "/^:/d; s/\t.*//")
    if [ -n "$out" ]; then
      echo "  ornek adaylar     : OK ($(echo "$out" | head -2 | tr "\n" " "))"
    elif [ -f /etc/kubernetes/admin.conf ] || [ -f /etc/rancher/k3s/k3s.yaml ]; then
      echo "  cluster erisimi   : YOK (kubeconfig?) — kontrol node icin HATA"; exit 1
    else
      echo "  worker node       : OK (kubeconfig beklenmez, alias+tamalama yeterli)"
    fi
    ns=$($__K8S_CMD get ns --no-headers 2>/dev/null | wc -l)
    [ "$ns" -gt 0 ] && echo "  ns adaylari (kaz) : OK ($ns ns)" || echo "  ns adaylari (kaz) : 0"
  ' || fail=1
done
[ $fail -eq 0 ] || { echo "SHELL_SETUP_KISMEN (yukaridaki uyarilara bakin)"; exit 1; }
echo "SHELL_SETUP_DONE  (yeni oturum gerekir: exit + yeniden ssh, veya: exec bash)"
