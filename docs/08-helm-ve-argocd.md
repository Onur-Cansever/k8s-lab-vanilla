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

## 3) ArgoCD sunucu — resmi Helm chart (lab standardı)

**Sabit varsayılanlar (her kurulumda):** NodePort **32080**, UI `http://<node-ip>:32080`
(insecure sunucu; https portu rastgele nodePort alır), `admin`/`admin1` (bcrypt, enforced),
UI'dan pod terminali açık (`exec.enabled: true`) ve `role:admin`'e exec yetkisi veren
RBAC satırı. Kullanım:

```bash
./k8s-lab-install.sh argocd <cp_ip>        # hepsini otomatik yapar (helm --wait + doğrulama)
```

`argocd-standalone.sh` şunları kurar/doğrular:

1. helm CLI yoksa kurar (`get.helm.sh/helm-latest-version`).
2. `values.yaml` yazar → **`/home/kuber/helm/argocd/values.yaml`** (kuber okunabilir;
   elle kontrol/tekrar kurulum için):

```yaml
server:
  service:
    type: NodePort
    nodePortHttp: 32080   # chart 10.x DUZ anahtar; default 30080 cakisabilir!
    nodePortHttps: null   # ayni svc'de iki port ayni nodePort ALAMAZ -> rastgele
configs:
  params:
    server.insecure: true   # argocd-server icinde TLS kapali -> temiz http
  cm:
    exec.enabled: true      # UI'dan pod terminali (docs: rbac#exec-resource)
  rbac:
    policy.csv: |
      p, role:admin, exec, create, */*, allow
  secret:
    # admin1 -> htpasswd -nbBC 10 "" admin1 | tr -d ':\n' | sed 's/$2y/$2a/'
    argocdServerAdminPassword: "$2a$10$bKXUkYvkBRbpwPrSywohVOaX2QoRN1YzzQvqSfPDb8.MWxvyMztV2"
    argocdServerAdminPasswordEnforced: true
```

> **Tuzak (10.20.2 ile dogrulandi):** NodePort anahtari `server.service.nodePort.https`
> DEGIL, `nodePortHttp`/`nodePortHttps`'tir. Yanlis anahtar sessiz kalir; chart'in
> default `nodePortHttps: 30443`'u Rancher'in 30443'üyle çakisir ve install patlar.
> **Tuzak 2 (v3.6.3):** REST giris noktasi `/api/v1/session` (v2'deki `/api/session`
> 404 doner). Script bu ucu token alana kadar 3 dk sabirla yoklar, olmazsa server'i
> restart edip tekrar dener.

3. `helm upgrade --install argocd argo/argo-cd --version 10.20.2 -n argocd --create-namespace --wait`
   (bozuk release varsa önce `helm uninstall`).
4. Doğrulama: `argocd-cm`'de `exec.enabled`, `argocd-rbac-cm`'de exec politikası,
   svc NodePort=32080, `/healthz` = 200 ve `admin/admin1` ile
   `POST /api/v1/session` token döner → **ARGOCD_STANDALONE_DONE**.

> `policy.csv` boş bırakılırsa ArgoCD varsayılanları geçerlidir; buradaki tek satır
> exec'i açar (`role:admin` built-in'dir ve `g, admin, role:admin` built-in'de gelir —
> bkz. argo-cd docs RBAC). exec ayrıca `configs.cm.exec.enabled: true` ister; ikisi
> birlikte olmadan UI terminal sekmesi görünmez/403 verir.

## 3.1) Elle kurulum (script yerine)
```bash
helm repo add argo https://argoproj.github.io/argo-helm && helm repo update
helm search repo argo/argo-cd --versions | head -3   # CH/APP surumunu gor
helm upgrade --install argocd argo/argo-cd --version 10.20.2 \
  -n argocd --create-namespace --wait -f /home/kuber/helm/argocd/values.yaml
argocd login <NODE_IP>:32080 --username admin --password admin1 --insecure
```
UI TLS'tir (self-signed → tarayıcı uyarısı normal). CLI `--insecure` ister.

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
