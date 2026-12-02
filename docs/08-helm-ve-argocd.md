# 08 — Helm CLI + ArgoCD (kurulum sonrası)

Sıfır bir ortamda Cilium/Rancher zaten `helm` ile kuruluyor; taze OL8'de helm
CLI **yoktur** ve ilk `helm install` patlar. GitOps için ArgoCD de kurulacaksa
ikisi aynı yerde bitsin diye bu ayrı nottur. **Kural: ArgoCD sunucusu binary
değil, kendi resmi Helm chart'ı ile kurulur** (`argo/argo-cd`); `argocd`
binary'si yalnız **istemci** (CLI) aracıdır.

Küme hazır ve `kuber` kullanıcısının kubeconfig'i çalışır durumda olmalı
(`kubectl get nodes` → Ready).

## 1) Helm CLI

```bash
# sürümü önce çöz (latest stable — repo kuralı: asla beta/alpha):
HV=$(curl -s https://get.helm.sh/helm-latest-version)   # 02.12.2026: v4.3.2
curl -fsSL -o /tmp/helm.tgz "https://get.helm.sh/helm-${HV}-linux-amd64.tar.gz"
tar -xzf /tmp/helm.tgz -C /tmp
sudo install -m 0755 /tmp/linux-amd64/helm /usr/local/bin/helm
helm version --short        # v3.x.y+g... olmali
```

Not: `helm-latest-version` ucu o anki stable sürümü verir (helm 4.x dönemine
girildi). Script'lerde URL'i sabitle. `rancher-install.sh` içindeki 3.15.4 pinni
eski lab'lardaki değerdir — 3.x de bu chart'larla çalışır; elle kurulumda
latest stable kullan, karışık ortamda sürümü `helm version` ile teyit et.

## 2) ArgoCD CLI (istemci)

```bash
AV=$(curl -s https://api.github.com/repos/argoproj/argo-cd/releases/latest |
     grep '"tag_name"' | cut -d'"' -f4)              # orn: v3.6.3
curl -fsSL -o /tmp/argocd \
  "https://github.com/argoproj/argo-cd/releases/download/${AV}/argocd-linux-amd64"
sudo install -m 0755 /tmp/argocd /usr/local/bin/argocd
argocd version --client
```

## 3) ArgoCD sunucu — resmi Helm chart

```bash
helm repo add argo https://argoproj.github.io/argo-helm && helm repo update
helm search repo argo/argo-cd --versions | head -3   # CH/APP surumunu gor
helm install argocd argo/argo-cd --version 10.20.2 \
  -n argocd --create-namespace --wait                # appVersion: ArgoCD v3.6.3
kubectl -n argocd get pods                            # hepsi Running/Completed
```

Lab'da ingress/LB varsayılmaz → sunucuya NodePort ile açılır:

```bash
kubectl -n argocd patch svc argocd-server -p \
  '{"spec":{"ports":[{"name":"http","port":80,"targetPort":"http","nodePort":30080}]}}'
kubectl -n argocd get svc argocd-server               # 80:30080 belirgin olsun
ADMIN=$(kubectl -n argocd get secret argocd-initial-admin-secret \
        -o jsonpath='{.data.password}' | base64 -d)
argocd login <NODE_IP>:30080 --username admin --password "$ADMIN" --insecure
argocd app list                                         # bos liste = OK
argocd account update-password                          # ilk is: admin sifresini degistir
```

UI: `http://<NODE_IP>:30080` → `admin` / `$ADMIN`. İlk `argocd login` HTTP
için `--insecure` zorunludur; TLS sertifika eşleşmesi NodePort IP'siyle
doğru çalışmaz (kube API gibi düşünme, svc ClusterIP sertifikası taşır).

## 4) Geri alma

```bash
helm uninstall argocd -n argocd
kubectl delete ns argocd
sudo rm /usr/local/bin/argocd        # helm binary kalir (Cilium/Rancher onuyla kuruluyor)
```

## Doğranmış lab notları
- Chart 10.x, ArgoCD v3.2+ gerektirir → kubeadm ≥1.31 lab'larda sorun değil;
  `appVersion`'a bakmadan chart'ın en yenisini alma, `--version` ile sabitle.
- `redis-ha` pod'ları chart ile gelir; tek node lab'da 3 redis-HA pod uçar —
  kaynak sıkışıksa `--set redis-ha.enabled=false` (harici redis yoksa dikkatli).
- k3s tabanlı lab'larda (`k8s-lab-k3s`) helm CLI **gereksizdir**: k3s gömülü
  helm taşır; 2. ve 3. adımlar orada aynıdır.
