# Qlip

Mac için pano geçmişi, ekran görüntüsü arşivi ve şifre kasası. Menü çubuğunda çalışır, **⌘⇧V** ile açılır.

![Qlip](docs/screenshots/graphite-history.png)

## Neler yapar

- **Pano geçmişi.** Kopyaladığın metin, biçimli metin, bağlantı, renk kodu, dosya ve görseller birikir. Arama, tür filtreleri ve sabitleme vardır.
- **Ekran görüntüleri.** ⌘⇧5 ile "Panoya kopyala" seçilerek ya da ⌘⌃⇧4 ile alınan görüntüler saklanır. İçlerindeki metin cihaz üzerinde tanınır, aramada çıkar ve tek tıkla kopyalanır.
- **Çoklu yapıştırma.** ⇧↑↓ ya da ⌘-tık ile birkaç öğe seçilir. Metinler seçim sırasıyla birleştirilip tek seferde, görseller sırayla yapıştırılır.
- **Hızlı erişim.** Öğeye tek tık ya da ↩ ile yapıştırır, ⌥↩ ile düz metin yapıştırır. ⌘1–⌘9 sıradaki öğeyi anında yapıştırır. Öğeler sürükle-bırak ile de taşınabilir.
- **Şifre kasası.** Hesap şifreleri AES-256-GCM ile şifrelenmiş olarak saklanır. Kasa Touch ID ya da Mac parolasıyla açılır. Kopyalanan şifre pano geçmişine yazılmaz ve süre dolunca panodan silinir. Ekran kilitlenince kasa kilitlenir. Güçlü şifre üretici, parolalı yedek ve Chrome/Safari/1Password/Bitwarden CSV içe aktarımı vardır.
- **Gizlilik.** Şifre yöneticilerinin gizli kopyaları hiç kaydedilmez. İstenen uygulamalar yok sayılabilir. Her şey yalnızca bu Mac'te durur, hiçbir yere gönderilmez.
- **Temalar.** Sistem, Grafit, Kâğıt, Nord, Mocha, Solarized ve Gül temaları, iki panel boyutu ve üç yazı boyutu vardır.

| | |
|---|---|
| ![](docs/screenshots/multi.png) | ![](docs/screenshots/image.png) |
| ![](docs/screenshots/paper-vault.png) | ![](docs/screenshots/nord-vault.png) |

## Kurulum

Qlip'i kaynaktan derleyip kurmak için [Geliştirme](#geliştirme) bölümüne bak.

### İlk açılışta

- **Doğrudan yapıştırma** için Sistem Ayarları → Gizlilik ve Güvenlik → Erişilebilirlik'te Qlip'e izin ver. İzin yoksa Qlip öğeyi kopyalar, ⌘V ile sen yapıştırırsın.
- ⌘⇧V, Chrome ve Slack'te "biçimsiz yapıştır" kısayoludur; Qlip çalışırken onu devralır. İstersen Ayarlar → Genel'den başka bir kısayol seç.

## Kısayollar

| Tuş | İş |
|---|---|
| ⌘⇧V | Qlip'i aç / kapat |
| ↑ ↓ | Gezin |
| ↩ / ⌥↩ | Yapıştır / düz metin yapıştır |
| ⌘1 … ⌘9 | Sıradaki öğeyi hemen yapıştır |
| ⇧↑↓, ⌘-tık | Çoklu seçim |
| ⌘C · ⌘P · ⌘⌫ | Kopyala · sabitle · sil |
| ⇥ | Geçmiş ↔ Kasa |
| ⌘N · ⌘E · ⌘B · ⌘L | Kasa: yeni · düzenle · kullanıcı adını kopyala · kilitle |
| ⌘, | Ayarlar |


## Geliştirme

Xcode gerekmez; Command Line Tools yeterli.

```bash
scripts/build-app.sh
```

Bu komut `dist/Qlip.app` üretir: Apple Silicon + Intel, macOS 14 ve üstü. Kurmak için onu **Applications** klasörüne kopyala:

```bash
ditto dist/Qlip.app /Applications/Qlip.app && open /Applications/Qlip.app
```


**Veri konumu:** `~/Library/Application Support/Qlip/`. İçinde `qlip.sqlite` (geçmiş), `images/` (görseller) ve `vault.bin` (şifreli kasa) bulunur. Kasa anahtarı Anahtar Zinciri'nde "Qlip Kasa Anahtarı" adıyla durur.

