#if DEBUG
    import LibraryWriter
    import Photos
    import SpacelyCore
    import SwiftUI
    import os

    /// Debug screen for the UI test `LibraryDeletionUITests` (`-SpacelyDeletionCheck YES`).
    ///
    /// Deleting from the library always requires a system alert that only a UI test can tap. The screen creates a few
    /// photos, adds the assets left by `SpacelyIntegrationTests`, and deletes everything with a single
    /// `PhotoKitLibraryWriter.deleteAssets` call.
    struct DeletionCheckView: View {
        /// Also written by `TestLibrary` in the integration tests.
        static let integrationTestAssetsKey = "SpacelyIntegrationTestAssetIDs"
        static let sampleCount = 3

        @State
        private var ids: [String] = []
        @State
        private var status = "Подготовка…"

        var body: some View {
            VStack(spacing: 24) {
                Text(verbatim: status)
                    .font(.title2)
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("debug.deletion.status")
                Button {
                    Task { await delete() }
                } label: {
                    // Debug screen: strings aren't localized.
                    Text(verbatim: "Удалить одним вызовом")
                }
                .buttonStyle(.borderedProminent)
                .disabled(ids.isEmpty)
                .accessibilityIdentifier("debug.deletion.delete")
            }
            .padding()
            .task { await prepare() }
        }

        private func prepare() async {
            do {
                let samples = try await Self.createSamplePhotos(count: Self.sampleCount)
                // PhotoKit doesn't return hidden assets while the Hidden album is locked, so they can't be deleted.
                let leftovers = Self.existingIDs(
                    UserDefaults.standard.stringArray(forKey: Self.integrationTestAssetsKey) ?? [])
                ids = samples + leftovers
                status = "Готово к удалению: \(ids.count)"
            } catch {
                status = "Ошибка: \(error.localizedDescription)"
            }
        }

        private func delete() async {
            do {
                try await PhotoKitLibraryWriter().deleteAssets(withIDs: ids)
                let remaining = Self.existingCount(ids)
                if remaining == 0 {
                    UserDefaults.standard.removeObject(forKey: Self.integrationTestAssetsKey)
                    status = "Удалено: \(ids.count)"
                } else {
                    status = "Осталось после удаления: \(remaining)"
                }
            } catch LibraryError.deletionDeclined {
                status = "Отклонено, на месте: \(Self.existingCount(ids))"
            } catch {
                status = "Ошибка: \(error.localizedDescription)"
            }
        }

        private static func existingCount(_ ids: [String]) -> Int {
            existingIDs(ids).count
        }

        private static func existingIDs(_ ids: [String]) -> [String] {
            let options = PHFetchOptions()
            options.includeHiddenAssets = true
            var existing: [String] = []
            PHAsset.fetchAssets(withLocalIdentifiers: ids, options: options)
                .enumerateObjects { asset, _, _ in existing.append(asset.localIdentifier) }
            return existing
        }

        /// Creating assets, unlike deleting them, needs no confirmation.
        ///
        /// `nonisolated`: the App target defaults to MainActor isolation, and the `performChanges` closure would
        /// inherit it, while PhotoKit calls it on its own queue (runtime crash).
        nonisolated private static func createSamplePhotos(count: Int) async throws -> [String] {
            let images = (0..<count).map { index in
                UIGraphicsImageRenderer(size: CGSize(width: 64, height: 64)).image { context in
                    UIColor(hue: CGFloat(index) / CGFloat(count), saturation: 0.8, brightness: 0.9, alpha: 1).setFill()
                    context.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
                }
            }
            let created = OSAllocatedUnfairLock<[String]>(initialState: [])
            try await PHPhotoLibrary.shared().performChanges {
                for image in images {
                    let request = PHAssetChangeRequest.creationRequestForAsset(from: image)
                    if let id = request.placeholderForCreatedAsset?.localIdentifier {
                        created.withLock { $0.append(id) }
                    }
                }
            }
            return created.withLock { $0 }
        }
    }
#endif
