import SwiftUI
import Kingfisher

struct KingfisherImageView: View {
    
    @Environment(\.displayScale) private var displayScale
    
    private let image: String
    private let width: CGFloat
    private let height: CGFloat
    
    init(image: String, width: CGFloat = 80, height: CGFloat = 80) {
        self.image = image
        self.width = width
        self.height = height
    }
    
    var body: some View {
        KFImage(URL(string: image))
            .placeholder {
                Color.gray.opacity(0.2)
                    .frame(width: width, height: height)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            .retry(maxCount: 1, interval: .seconds(0.5))
            .onFailure { _ in /* show fallback if needed */ }
            .loadDiskFileSynchronously() // show disk-cached image immediately if present
            .cacheOriginalImage()        // keep original in cache for future sizes if needed
            .cacheMemoryOnly(false)      // allow disk cache too
            .setProcessor(DownsamplingImageProcessor(size: CGSize(width: 80, height: 80)))
            .scaleFactor(displayScale)
            .fade(duration: 0.2)
            .resizable()
            .scaledToFill()
            .frame(width: width, height: height)
            .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}

