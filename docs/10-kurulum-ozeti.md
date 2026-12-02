# 10 — Kurulum Özeti (standart son adım)

Her kurulumdan **sonra `summary` adımı mutlaka koşar** ve standart mini özeti üretir.
Amaç: dokümanı takip eden biri aynı sırayla kurup aynı formatta kanıt/erişim özeti üretebilsin
(tekrarlanabilirlik + devir teslim).

## Kullanım (driver)
```bash
CLUSTER_NAME=vlan116-uygulamasrv ./k8s-lab-install.sh summary 172.30.16.50   # vanilla
CLUSTER_NAME=vlan116-k3s         ./k3s-lab-install.sh summary 172.30.16.50   # k3s
# env: NOTE="..." (opsiyonel serbest not), OZET_DIR (default ~/k8s-labs/ozetleri), RANCHER_HOST
```
Çıktı hem ekrana basılır hem `OZET_DIR/<CLUSTER_NAME>-<zaman>.md` dosyasına kaydedilir.
Rapor **Markdown formatındadır** — chat/ticket/wiki'ye olduğu gibi yapıştırılabilir.

## Sabit format (script'in çıktısı budur — alanlar eksilmez)
```markdown
# Kurulum Özeti — <cluster-adi>

- **Tarih**: YYYY-MM-DD HH:MM:SS +03
- **Dağıtım**: vanilla kubeadm v1.37.x · CNI: cilium 1.20.5 (kube-proxy replacement) · LB: NodePort (MetalLB kurulmadi)
- **Ağ**: pod=`192.168.0.0/16` · service=`10.96.0.0/12`
- **Test**: **TEST_PASS** — nginx 3→1→3 ölçek + dağılım kanıtı (log: `/root/.rsh-remote-test.sh.log`)
- **Not**: —

## Nodelar (N/N Ready)

| Node | IP | Rol | Durum | Sürüm |
|---|---|---|---|---|
| <node> | <ip> | control-plane/(worker) | Ready | v1.37.x |

## Servisler

| Servis | Erişim | Tür | Not |
|---|---|---|---|
| kube-api | `https://<cp>:6443` | — | kubectl buraya bağlanır |
| <svc> | `http://<cp>:<nodeport>` | NodePort | <ns>/<svc> |
| **Rancher UI** | `https://<cp>:30443/` | NodePort | admin / `<bootstrap-pw>` (healthz=200, self-signed; hosts: <cp-ip> <rancher-host>) |
| **ArgoCD UI** | `http://<cp>:32080/` | NodePort | admin / admin1 (healthz=200; exec acik; values: `~kuber/helm/argocd/values.yaml`) |

## Kullanıcılar

- kuber / kuber — wheel + sudo NOPASSWD (kubeadm,kubectl); kubeconfig `~kuber/.kube/config` **OK**

<!-- OZET_BITI <cluster-adi> -->
```
(k3s varyantında `Dağıtım` satırı `k3s v... · CNI: flannel + kube-proxy (k3s gömülü)` gösterir;
node rolleri `server(cp)/(agent)` etiketlenir; test logu `/root/.rsh-remote-k3s-test.sh.log`.)
Servis tablosu **gerçeği yansıtır**: nginx testi `TEST_PASS → TEMIZLIK_OK` ile bittiyse
`nginx-lab` artık yoktur (test kalıntısı turnkey teslimde silinir) — dağılım kanıtı test
logundadır. Son satırdaki `OZET_BITI` işareti HTML yorumudur: render'da görünmez, driver bütünlük kontrolü için kullanır.

## Kurallar
1. **Sıra:** `... test → kuber → shell → rancher (varsa) → argocd (varsa) → summary`. Özet en son koşar ki Rancher/ArgoCD/parola alanları dolsun; Rancher/ArgoCD sonra kurulursa **özet yeniden üretilir**.
2. **Gizlilik:** Özet gerçek IP + parola içerir → **repoya commit'lenmez** (docs/README'ye de yapıştırılmaz); driver'daki `OZET_DIR` dışarıdan paylaşılır. Repoda yalnız bu **format şablonu** durur.
3. `summary.sh` kontrol node'da kendi okuduğu gerçek değerleri basar; elle yazılmaz, elle düzeltilmez.
4. Test logunda `TEST_PASS` yoksa özet `Dikkat:` satırıyla uyarır — özetin kendisi sessiz yalan söylemez.
