# 09 — Cluster admin kullanıcısı: `kuber`

`kubectl`/`kubeadm` operasyonları **root yerine `kuber`** kullanıcıyla yürütülür
(27.11 şirket VM'lerinde doğrulanmış desen; 02.12.2026'da script'lendi).

## Kural
- Kullanıcı: `kuber`, parola = kullanıcı adı (varsayılan; `KUBER_PW` ile değiştirilir), `wheel` üyesi.
- `sudoers.d/kuber`: `NOPASSWD: /usr/bin/kubeadm, /usr/bin/kubectl`.
- Controller'da `~kuber/.kube/config` = `admin.conf` kopyası; `/etc/kubernetes` sahipliği kuber'a devredilir.
- Worker'larda kullanıcı açılır, kubeconfig adımı atlanır (admin.conf yoktur).
- Bileşenler (kubelet, containerd, statik pod'lar) systemd ile **root** çalışmaya devam eder — tam rootless/userns değil.

## Kullanım
```bash
cd scripts
./k8s-lab-install.sh kuber 172.30.16.50 172.30.16.51 ...   # her node'ta (init sonrası)
# sır: init/join -> kuber -> shell (shell adımı kuber'a k alias + tab tamalama kurar)
```

## Doğrulama (script kendi yapar, controller'da)
```bash
sudo -u kuber bash -lc 'kubectl get nodes'   # veya kuber'a ssh ile: kubectl get nodes
```

## LB yoksa: NodePort senaryosu
`SKIP_METALLB=1 ./k8s-lab-install.sh init <cp>` → MetalLB kurulmaz.
Test: `SERVICE_TYPE=NodePort ./k8s-lab-install.sh test <cp>` → nginx Service **30080** NodePort ile
açılır ve dağıtım/scale kanıtı `http://<cp_ip>:30080/` üzerinden koşulur (Cilium kube-proxy
replacement NodePort'u kendisi yük dengeler; ek load balancer gerekmez).
