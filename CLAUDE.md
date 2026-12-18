# Taht Savunması

Kullanıcı Türkçe yazar; Türkçe yanıt ver.

## Fikir
Tuvalette oynanan AR savunma oyunu. Oyuncu odayı tarar, kapıdan giren minik savaşçılara karşı gerçek yüzeylere savunma kurar: okçu lavabo/tezgâha, sur ve kılıççı zemine. Düşman zeminde kapıdan tahta yürür. Eski teknoloji (ok, sur, merdivenci, koçbaşı) ve yeni teknoloji (füze, bomba, taret, drone, tank) çağları var. Oynanan konuma göre puan çarpanı: gezen daha çok puan alır.

## Durum
- `ios/` — ARKit + SceneKit + SwiftUI uygulaması (iOS 16+). GitHub Actions'ta derleniyor (`.github/workflows/ios.yml`), ama henüz gerçek iPhone'da denenmedi. Öncelik bu.
  - `Game.swift` oyun mantığı ve AR, `Units.swift` modeller (hazır SceneKit şekilleri), `Places.swift` konum puanı, `ContentView.swift` arayüz.
  - Signing: DEVELOPMENT_TEAM boş; Xcode'da Team seçilmeli. Bundle id `com.kocerozan.tahtsavunmasi`.
- `index.html` — ilk 2D web sürümü, https://kocerozan.github.io/Savunma/ (gh-pages dalı). Kullanıcı bunu yeterli bulmadı; gerçek AR istiyor.

## Sıradaki işler
1. iPhone'a kurup denemek, çıkan sorunları düzeltmek.
2. Bilinen eksikler: ses yok; gerçek eşyaların arkasında kalma (occlusion) yok; yuvarlak lavabo içi düzlem olarak algılanmayabilir (LiDAR'lı cihazda sceneReconstruction mesh'i düşünülebilir).
3. Android sürümü (WebXR ya da ARCore).
4. Oyuncular arası ortak sıralama (şu an puan yalnızca cihazda).
