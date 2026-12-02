# k8s-lab-vanilla — 1 CP + N Worker Vanilla Kubernetes Lab

Oracle Linux 8.10 VM'leri üzerinde **kubeadm** ile kurulan; 1 control plane +
1..N worker, Cilium CNI (kube-proxy replacement), MetalLB (LoadBalancer), nginx LB/scale testi ve
(ayrılabilir) Rancher GUI içeren, **tam geri alınabilir** test ortamı.

> **Durum (24.11.2026): KURULDU + TEST EDİLDİ (online VE offline).**
> Online: 1CP+3W, nginx LB dağılım kanıtlı (docs/03).
> Offline: imaj store'u sıfırlanmış VM'ler **yalnızca yerel cache'ten**
> kurulu + aynı test `TEST_PASS` (docs/03, offline bölümü).
> **02.12.2026:** Kurumsal VLAN'lerde iki bağımsız cluster kuruldu (1CP+3W ve 1CP+2W,
> k8s v1.37.3): MetalLB'siz **NodePort** senaryosu + her cluster'da kendi Rancher'i
> (docs/09), standart son adım **kurulum özeti** (`summary`, docs/10). Yeni dersler:
> NTP kapalı kurumsal template (chronyd şart), containerd shim/birim yoksa elle kurulur.

## Tek giriş noktası

```bash
cd scripts
MODE=online  ./k8s-lab-install.sh base  192.168.10.73 192.168.10.74 ...   # her VM (cgroup v2 varsa reboot+2.pass)
MODE=online  ./k8s-lab-install.sh init  192.168.10.73                     # controller (SKIP_METALLB=1 → LB yok)
MODE=online  ./k8s-lab-install.sh join  192.168.10.73 192.168.10.74 ...    # 1..N worker
MODE=online SERVICE_TYPE=NodePort ./k8s-lab-install.sh test 192.168.10.73 # nginx+LB/NodePort+scale+checklist
MODE=online  ./k8s-lab-install.sh kuber 192.168.10.73 ...                  # cluster admin 'kuber' (docs/09)
MODE=online  ./k8s-lab-install.sh shell 192.168.10.73 ...                  # k alias + tab tamalama
MODE=online  ./k8s-lab-install.sh rancher 192.168.10.73                    # (ops.) Rancher NodePort 30443 (docs/05)
CLUSTER_NAME=<ad> ./k8s-lab-install.sh summary 192.168.10.73               # SON ADIM: mini kurulum özeti (docs/10)
MODE=online  ./k8s-lab-install.sh teardown <ip...>                        # geri alma
```

**Offline** (hedef ortamda internet yoksa) — `OFD` dizini her VM'de aynı yolda:
```bash
MODE=offline OFD=/root/offline ./k8s-lab-install.sh base <ip...>
# OFD icerigi + uretim: ../offline/README.md
```
Her sub-komut adım adım echo yazar; başarısız adım non-zero exit verir.
`1 CP + 1 worker` için `join`'a tek ip verilir; `1 CP + N worker` için N ip.

## Mimari (bu lab)

| VM | IP | Rol |
|---|---|---|
| controller | 192.168.10.73 | Control Plane |
| worker1-3 | 192.168.10.74-76 | Worker |

4 vCPU / 8 GiB / 40 GiB, libvirt `default` ağı (192.168.10.0/24),
MetalLB havuzu 192.168.10.80-84 (L2).

## Sürümler (test edilmiş)

| Bileşen | Sürüm |
|---|---|
| Kubernetes | v1.37.2 |
| containerd | 2.0.14 (CRI v1; OL8 deposunda yok → tarball) |
| Cilium | v1.20.5 (kube-proxy replacement) |
| MetalLB | v0.16.2 |
| nginx (test) | 1.25 |

## Dokümantasyon

| # | Belge | İçerik |
|---|---|---|
| 00 | [docs/00-planimiz.md](docs/00-planimiz.md) | Plan, varsayımlar |
| 01 | [docs/01-gereksinimler.md](docs/01-gereksinimler.md) | Donanım/OS/swap/cgroup/internet |
| 02 | [docs/02-adim-adim-kurulum.md](docs/02-adim-adim-kurulum.md) | Script çıktılarının elle karşılığı |
| 03 | [docs/03-test-senaryosu.md](docs/03-test-senaryosu.md) | nginx+LB+scale; **ölçülmüş online+offline sonuçlar** |
| 04 | [docs/04-checklist.md](docs/04-checklist.md) | Paket/node/LB/trafik kontrol case'leri |
| 05 | [docs/05-rancher-gui.md](docs/05-rancher-gui.md) | Rancher GUI (metakümese) |
| 06 | [docs/06-geri-alma.md](docs/06-geri-alma.md) | Teardown, tek VM çıkarma, sıfırlama |
| 07 | [docs/07-kabuk-konforu.md](docs/07-kabuk-konforu.md) | k alias + tab tamamlama |
| 08 | [docs/08-helm-ve-argocd.md](docs/08-helm-ve-argocd.md) | Helm CLI + ArgoCD (resmi helm ile) — kurulum sonrası |
| 09 | [docs/09-kuber-ve-nodeport.md](docs/09-kuber-ve-nodeport.md) | kuber admin kullanıcısı + MetalLB'siz NodePort senaryosu |
| 10 | [docs/10-kurulum-ozeti.md](docs/10-kurulum-ozeti.md) | **Standart son adım:** mini kurulum özeti formatı (servis linkleri, admin/parola) |

## Dersler (kurulumda yaşandı, script'e işlendi)
- swap → fstab'da KALICI yorumlanmazsa reboot'ta geri açılır, kubelet crash-loop
- containerd 1.7 → CRI v1 yok; 2.0.14 tarball + `/usr/local/bin` + unit override
- `containerd config default` v3 yazar → `version = 2` yapılmalı
- join token: `kubeadm token create --print-join-command` (manuel hash çalışmaz)
- MetalLB: controller `available` olmadan pool apply'si webhook'ta düşer → bekle+retry
- tek node CP'de MetalLB/Rancher pod'ları control-plane taint'e takılır → toleration
- (27.11) **Tek node = CP + worker:** nginx gibi user workload'lar CP node'a kubeadm'in `control-plane:NoSchedule` taint'i yüzünden konumlanamaz → taint'i KALDIR (`kubectl taint nodes --all node-role.kubernetes.io/control-plane-`); multi-node'da taint kalır, yalnız sistem pod'ları toleration alır
- (27.11) **containerd CRI CNI cache tek seferlik:** `/opt/cni/bin` boşken başlayan containerd (örn. wipe sonrası) "cni plugin not initialized" durumunu cache'leyip retry ETMEZ → node Cilium sağlıklı da olsa NotReady kalır; CNI kuruluken `systemctl restart containerd`
- (27.11) **Cilium chart `operator.replicas` default 2** → tek node'da 2. operator host-port çakışmasından Pending kalır; tek node: `--set operator.replicas=1` (anahtar `operator.*`, `ciliumOperator.*` değil — yanlış anahtar sessizce geçersiz)
- (27.11) **Cilium default IPAM havuzu 10.0.0.0/8** → podlar kubeadm `--pod-network-cidr`'a bakmadan 10.0.x alır; hizalamak için KURULUMDA `--set cluster.ipam.cidr=192.168.0.0/16` (mevcut node'da havuz yapışkan — sonra vermenin anlamı yok)
- (27.11) **kubeadm reset sonrası KUBE-SVC iptables kuralları kalabilir** (kube-proxy graceful durdurulmazsa) → adanmış VM'de `iptables -t nat -F` ile temizle, yoksa eski ClusterIP hash'leri yeni cluster'ın NodePort'larını karıştırmaz ama gürültü + sürpriz
- (27.11) **Cluster admin: `kuber` (non-root) user** — `/etc/kubernetes` + kubeconfig kuber'a ait (`chown -R kuber:kuber`), kubeadm sudoers NOPASSWD ile kuber tarafından yürütülür; bileşenler systemd ile root çalışır (tam rootless/userns 1.37'de Beta, resmî kubeadm akışı yok — kullanılmaz)
- (30.11) **root'un `~/.kube/config`'i olmayan node** (kuber-admin kurulumlarda görülür) → düz `kubectl` "localhost:8080 connection refused" verir; son adım `shell` alt-komutu (`docs/07`) bunu `admin.conf`'tan otomatik tamamlar + `k` alias/tab tamamlama kurar
