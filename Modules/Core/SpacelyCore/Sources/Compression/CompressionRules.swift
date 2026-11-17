import Foundation

/// Жёсткие правила из спецификации. Калибруемые коэффициенты — в `CompressionTuning`.
public enum CompressionRules {
    /// «Крупные видео» — больше 500 МБ (десятичные единицы, как в «Настройки → Хранилище»).
    public static let largeVideoThreshold: Int64 = 500_000_000

    /// Ожидаемая экономия ниже 20% — метка «Не стоит сжимать», файл не выбирается по умолчанию.
    public static let minimumWorthwhileSavings = 0.2

    /// Результат должен быть меньше 90% оригинала, иначе он отбрасывается («Уже оптимален»).
    public static let maximumResultRatio = 0.9

    /// Скриншоты сжимаются с качеством не ниже 0,8 и в исходном разрешении, чтобы текст оставался чётким.
    public static let screenshotMinimumQuality = 0.8

    /// Не больше 10 файлов за раз: столько можно выбрать в списке и в `PhotosPicker`, больше очередь не примет.
    /// Пачка из 10 крупных видео — уже десятки минут сжатия; следующую можно запустить, когда эта закончится.
    public static let maxBatchSize = 10

    /// Правило 90%: оставить ли результат сжатия.
    public static func isResultAccepted(originalSize: Int64, resultSize: Int64) -> Bool {
        guard originalSize > 0, resultSize > 0 else { return false }
        return Double(resultSize) < Double(originalSize) * maximumResultRatio
    }
}

/// Коэффициенты, которые уточняются калибровкой на тестовом наборе медиа (этап 3).
///
/// Все прогнозы и подбор битрейта читают их отсюда, поэтому калибровка меняет только `default`.
public struct CompressionTuning: Hashable, Sendable {
    /// Битрейт звука исходника, если он неизвестен (сканер не читает дорожки), бит/с.
    public var assumedSourceAudioBitrate: Int
    /// Во сколько раз H.264 нужен больший битрейт, чем HEVC, при том же качестве.
    public var h264BitrateMultiplier: Double
    /// Битрейт ∝ (число пикселей)^k: при уменьшении кадра битрейт падает медленнее площади.
    public var bitrateResolutionExponent: Double
    /// Размер HEIC при качестве `referenceQuality` в исходном разрешении — доля размера оригинала по его формату.
    ///
    /// Размер оригинала уже отражает сложность снимка (шум, детали, гладкий фон), поэтому доля от него
    /// стабильнее, чем байт на пиксель: на калибровочном наборе разброс доли для JPEG — 0,3…0,5,
    /// байт на пиксель — в 5 раз.
    public var photoSizeRatio: [PhotoFormat: Double]
    /// Качество HEIC, для которого задана `photoSizeRatio`.
    public var referenceQuality: Double
    /// Размер HEIC растёт как e^(k · (качество − referenceQuality)).
    public var qualitySizeExponent: Double
    /// Размер HEIC ∝ (число пикселей)^k: в уменьшенном кадре деталей на пиксель больше,
    /// поэтому размер падает медленнее площади.
    public var photoResolutionExponent: Double
    /// Запасная оценка размера оригинала (KVC `fileSize` недоступен): битрейт видео iPhone в 1080p,
    /// HEVC, 30 кадр/с, бит/с. Для другого кадра пересчитывается через `bitrateResolutionExponent`.
    public var fallbackVideoBitrate: Int
    /// Запасная оценка размера оригинала: байт на пиксель по формату фото.
    public var fallbackPhotoBytesPerPixel: [PhotoFormat: Double]
    /// Парное видео Live Photo (сканер знает только его размер): длительность, с.
    public var livePhotoVideoDuration: Double
    /// Парное видео Live Photo: длинная сторона кадра, px.
    public var livePhotoVideoLongSide: Int
    /// Парное видео Live Photo: частота кадров.
    public var livePhotoVideoFrameRate: Double

    public init(
        assumedSourceAudioBitrate: Int = 160_000,
        h264BitrateMultiplier: Double = 1.5,
        bitrateResolutionExponent: Double = 0.75,
        // Предварительно, по калибровке на 8 фото (16.11.2026): JPEG — медиана 5 файлов, HEIC — один снимок
        // iPhone, PNG — два скриншота. RAW и прочее — оценка до калибровки на реальных файлах.
        photoSizeRatio: [PhotoFormat: Double] = [
            .heic: 0.87, .jpeg: 0.41, .png: 0.15, .raw: 0.12, .gif: 1, .other: 0.3,
        ],
        referenceQuality: Double = 0.7,
        qualitySizeExponent: Double = 2.5,
        photoResolutionExponent: Double = 0.75,
        // «Настройки → Камера → Видеозапись»: 1080p30 — 60 МБ, 4K30 — 170 МБ за минуту.
        fallbackVideoBitrate: Int = 8_000_000,
        // HEIC 12 Мп ≈ 2,4 МБ, JPEG 12 Мп ≈ 4 МБ, PNG-скриншот ≈ 2 МБ, ProRAW 48 Мп ≈ 75 МБ.
        fallbackPhotoBytesPerPixel: [PhotoFormat: Double] = [
            .heic: 0.2, .jpeg: 0.35, .png: 0.6, .raw: 1.6, .gif: 0.5, .other: 0.5,
        ],
        // Live Photo iPhone: ≈3 с, 1440 × 1080 (1920 × 1440 у 48 Мп-камер), 30 кадр/с. До калибровки на устройстве.
        livePhotoVideoDuration: Double = 3,
        livePhotoVideoLongSide: Int = 1440,
        livePhotoVideoFrameRate: Double = 30
    ) {
        self.assumedSourceAudioBitrate = assumedSourceAudioBitrate
        self.h264BitrateMultiplier = h264BitrateMultiplier
        self.bitrateResolutionExponent = bitrateResolutionExponent
        self.photoSizeRatio = photoSizeRatio
        self.referenceQuality = referenceQuality
        self.qualitySizeExponent = qualitySizeExponent
        self.photoResolutionExponent = photoResolutionExponent
        self.fallbackVideoBitrate = fallbackVideoBitrate
        self.fallbackPhotoBytesPerPixel = fallbackPhotoBytesPerPixel
        self.livePhotoVideoDuration = livePhotoVideoDuration
        self.livePhotoVideoLongSide = livePhotoVideoLongSide
        self.livePhotoVideoFrameRate = livePhotoVideoFrameRate
    }

    public static let `default` = CompressionTuning()
}
