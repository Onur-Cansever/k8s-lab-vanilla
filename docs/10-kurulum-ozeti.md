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
Çıktı hem ekrana basılır hem `OZET_DIR/<CLUSTER_NAME>-<zaman>.txt` dosyasına kaydedilir.

## Sabit format (script'in çıktısı budur — alanlar eksilmez)
```
========================================
KURULUM OZETI — <cluster-adi>
========================================
Tarih        : YYYY-MM-DD HH:MM:SS +03
Dagitim      : vanilla kubeadm v1.37.x | CNI: cilium 1.20.5 (kube-proxy replacement) | LB: NodePort (MetalLB kurulmadi)
Node'lar (N Ready N/N):
  <node>  <ip>  <control-plane|(worker)>  Ready  v1.37.x
Ag           : pod=192.168.0.0/16 service=10.96.0.0/12
Servisler    :
  kube-api    https://<cp>:6443
  <svc>       http://<cp>:<nodeport>  (NodePort <ns>/<svc>)
  Rancher UI  https://<cp>:30443/   login: admin  parola: <bootstrap-pw>   (self-signed; healthz=200; hosts: <cp-ip> <rancher-host>)
Kullanicilar : kuber/kuber  wheel + sudo NOPASSWD (kubeadm,kubectl)  kubeconfig: ~kuber/.kube/config [OK]
Test         : TEST_PASS (nginx 3->1->3 dagilim kaniti; log: /root/.rsh-remote-test.sh.log)
Not          : —
========================================
```
(k3s varyantında `Dagitim` satırı `k3s v... | CNI: flannel + kube-proxy (k3s gomulu)` gösterir;
node rolleri `server(cp)/(agent)` etiketlenir; test logu `/root/.rsh-remote-k3s-test.sh.log`.)

## Kurallar
1. **Sıra:** `... test → kuber → shell → rancher (varsa) → summary`. Özet en son koşar ki Rancher/parola alanları dolsun; Rancher sonra kurulursa **özet yeniden üretilir**.
2. **Gizlilik:** Özet gerçek IP + parola içerir → **repoya commit'lenmez** (docs/README'ye de yapıştırılmaz); driver'daki `OZET_DIR` dışarıdan paylaşılır. Repoda yalnız bu **format şablonu** durur.
3. `summary.sh` kontrol node'da kendi okuduğu gerçek değerleri basar; elle yazılmaz, elle düzeltilmez.
4. Test logunda `TEST_PASS` yoksa özet `Dikkat:` satırıyla uyarır — özetin kendisi sessiz yalan söylemez.
