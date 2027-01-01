# Taht Savunması

Kullanıcı Türkçe yazar; Türkçe yanıt ver.

## Fikir
Bu küçük bir kule savunması DEĞİL; banyoda geçen, izlenen bir savaş sahnesi (kullanıcının sözüyle "Normandiya çıkarması gibi"). Oyuncu odayı tarar, savunmasını gerçek yüzeylere dizer (zemin, tezgâh, lavabo; ağır silahlar duvara da), Başlat'a basar ve izler. Kapıdan aynı anda yüzlerce minik (6 cm) savaşçı akar ve savaş taht düşene kadar kesintisiz sürer.
- Eski çağ: piyade, okçu, koçbaşı, mancınık, şövalye komutan. Savunma: okçu, büyük okçu (balista), sur, kılıççılar.
- Yeni çağ: tüfekli asker, tank, drone, dev robot. Savunma: tüfekli, topçu, bariyer, nöbetçiler.
- Savunma birimleri sınırsız ve bedava (performans için tavan 300 birim, 14 sur). Savaş sırasında takviye dizilebilir; boş yere dokunmak ok yağmuru/bomba atar.
- LiDAR'sız telefonda da çalışmalı: düzlem algılama + tahmini düzlem + özellik noktaları; LiDAR varsa oda ağı gizleyici (occlusion) olarak kullanılır.
- Oynanan konuma göre puan çarpanı: gezen daha çok puan alır.

## Durum
- `ios/` — ARKit + SceneKit + SwiftUI (iOS 16+). GitHub Actions'ta derleniyor (`.github/workflows/ios.yml`), ama henüz gerçek iPhone'da denenmedi; denge ve performans ölçülmedi. Öncelik bu.
  - `Game.swift` savaş döngüsü, yerleştirme, yüzey bulma, gizleyiciler. `Units.swift` birim tanımları ve modeller (hazır SceneKit şekilleri, düzleştirilip önbelleğe alınır). `Places.swift` konum puanı. `ContentView.swift` arayüz.
  - Signing: DEVELOPMENT_TEAM boş; Xcode'da Team seçilmeli. Bundle id `com.kocerozan.tahtsavunmasi`.
- `index.html` — ilk 2D web sürümü (gh-pages). Kullanıcı bunu yeterli bulmadı.

## Sıradaki işler
1. iPhone'a kurup denemek, çıkan sorunları düzeltmek.
2. Sinematik kalite: ses ve müzik, gerçek 3D modeller ve animasyon (şu an kutu/silindir figürler), toz-duman parçacıkları, ceset/enkaz, kamera sarsıntısı, video kaydı.
3. Android sürümü (WebXR ya da ARCore).
4. Oyuncular arası ortak sıralama (şu an puan yalnızca cihazda).
