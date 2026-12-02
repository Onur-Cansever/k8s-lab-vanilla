# 07 — Kabuk Konforu (konfor adımı)

`k` = tab tamalamalı kubectl. Node'lara **sistem geneli** kurulur
(`/etc/profile.d/k8s-shell.sh`), eksik kubeconfig'leri de kullanıcı bazında
tamamlar.

## Ne kurulur

| Girdi | Amaç |
|---|---|
| `k` | kubectl (her yerde TAB çalışır; argümansız `kubectl help` basar) |
| `ka` | `k` ile aynı (alias sevenler için) |
| `kaz` | `kubectl -n <ns>` — ilk TAB **namespace** tamamlar, sonrası kubectl tamalaması |
| `kubeadm`, `helm` | tab tamalaması (binary varsa) |

Script `kubectl` paketini varsaymaz: paket yoksa otomatik `k3s kubectl`
tabanına düşer — iki lab arasında kas hafızası aynı kalır.

## Kurulum

```bash
# driver'dan (test geçtikten SONRA, son adım olarak):
MODE=online ./k8s-lab-install.sh shell 192.168.10.73 192.168.10.74 ...
```

Elle (node'da): `./shell-setup.sh`
- Hedef kullanıcılar: `root` + (varsa) `kuber`; değiştirme:
  `USERS="root admin" ./shell-setup.sh`
- `~/.kube/config` yoksa `/etc/kubernetes/admin.conf`'tan tamamlanır
  (kaynak belirtmek için: `KUBECFG=/yol/admin.conf ./shell-setup.sh`).
- Idempotentir — istenildiği kadar tekrar koşulabilir.

## Etkinleşme

Yeni oturumla gelir: `exit` + yeniden ssh (veya mevcut oturumda `exec bash`).

## Doğrulama

```bash
k get nodes                # calisir (kubectl get nodes)
complete -p k              # complete -F __start_kubectl k
complete -p kaz            # complete -F __k8s_kaz kaz
# canli test: "k get po" yazip TAB -> pods... adaylari gelir
#             "kaz kube" yazip TAB -> kube-system vb. namespace'ler gelir
```

`shell-setup.sh` bu kontrolleri kendi de basar ve `SHELL_SETUP_DONE` ile
biter (kontrol düşerse non-zero exit).

## Geri alma

```bash
rm -f /etc/profile.d/k8s-shell.sh   # kubeconfig'e dokunmaz
```

> **DERS:** "cluster admin = `kuber`" kurulan cluster'larda root'un
> `~/.kube/config`'i olmayabilir — düz `kubectl` yanıltıcı şekilde
> `localhost:8080 connection refused` verir. `shell-setup.sh` bunu
> `admin.conf`'tan otomatik tamamlar.
