import SwiftUI
import TVBoxCore

struct VodPosterCard: View {
    let item: VodItem

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .topTrailing) {
                posterArtwork
                    .aspectRatio(2.0 / 3.0, contentMode: .fill)
                    .frame(maxWidth: .infinity)
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(CinemaTheme.subtleBorder, lineWidth: 1)
                    )

                if !item.displayBadge.isEmpty {
                    Text(item.displayBadge)
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(isHighlightBadge ? CinemaTheme.obsidianBackground : .white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(isHighlightBadge ? CinemaTheme.amberGold : Color.black.opacity(0.72))
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .padding(6)
                        .lineLimit(1)
                }
            }

            Text(item.title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(CinemaTheme.primaryText)
                .lineLimit(1)
                .truncationMode(.tail)

            if !subtitleText.isEmpty {
                Text(subtitleText)
                    .font(.caption2)
                    .foregroundStyle(CinemaTheme.secondaryText)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
    }

    private var isHighlightBadge: Bool {
        let upper = item.displayBadge.uppercased()
        return upper == "4K" || upper == "1080P" || upper == "2K"
    }

    private var subtitleText: String {
        if !item.remarks.isEmpty && item.remarks != item.displayBadge {
            return item.remarks
        }
        let meta = [item.year, item.categoryName].filter { !$0.isEmpty }.joined(separator: " · ")
        return meta
    }

    @ViewBuilder
    private var posterArtwork: some View {
        if let url = URL(string: item.posterURL), !item.posterURL.isEmpty {
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let image):
                    image
                        .resizable()
                        .scaledToFill()
                default:
                    cinematicPlaceholderPoster
                }
            }
        } else {
            cinematicPlaceholderPoster
        }
    }

    private var cinematicPlaceholderPoster: some View {
        let palette = gradientColors(for: item.categoryId, seed: item.title)
        return ZStack(alignment: .bottomLeading) {
            LinearGradient(
                colors: palette,
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: iconName(for: item.categoryId))
                    .font(.title2)
                    .foregroundStyle(CinemaTheme.amberGold.opacity(0.85))
                Spacer()
                Text(item.title)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white.opacity(0.95))
                    .lineLimit(3)
                if !item.categoryName.isEmpty {
                    Text(item.categoryName)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(CinemaTheme.amberGold.opacity(0.9))
                }
            }
            .padding(10)
        }
    }

    private func iconName(for categoryId: String) -> String {
        switch categoryId {
        case "movie": return "film"
        case "series": return "tv.inset.filled"
        case "variety": return "sparkles.tv"
        case "anime": return "wand.and.stars"
        default: return "play.rectangle.on.rectangle"
        }
    }

    private func gradientColors(for categoryId: String, seed: String) -> [Color] {
        let hash = abs(seed.hashValue) % 4
        switch (categoryId, hash) {
        case ("movie", _):
            return [Color(red: 0.14, green: 0.17, blue: 0.25), Color(red: 0.06, green: 0.08, blue: 0.12)]
        case ("anime", _):
            return [Color(red: 0.18, green: 0.15, blue: 0.24), Color(red: 0.07, green: 0.08, blue: 0.13)]
        case ("series", _):
            return [Color(red: 0.12, green: 0.19, blue: 0.23), Color(red: 0.06, green: 0.08, blue: 0.12)]
        default:
            return [Color(red: 0.17, green: 0.16, blue: 0.20), Color(red: 0.06, green: 0.07, blue: 0.11)]
        }
    }
}
