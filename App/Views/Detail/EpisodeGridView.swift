import SwiftUI
import TVBoxCore

/// Uniform 2/3/4-column episode card grid shared by Detail Page and Fullscreen Drawer.
/// Automatically selects column count from episode name lengths, supports segmented navigation,
/// ascending/descending sort sync, and refreshes immediately on source switch.
struct EpisodeGridView: View {
    let episodes: [PlayEpisode]
    let selectedEpisodeIndex: Int
    @Binding var isReversed: Bool
    @Binding var selectedSegmentIndex: Int
    let isCompactDrawer: Bool
    let onSelectEpisode: (PlayEpisode) -> Void

    private var plan: EpisodeGridLayoutPlan {
        EpisodeGridLayoutCalculator.buildPlan(
            episodes: episodes,
            reversed: isReversed,
            selectedSegmentIndex: selectedSegmentIndex,
            segmentSize: 30,
            isCompactDrawer: isCompactDrawer
        )
    }

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 8), count: plan.columnCount)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Segment Bar & Sort Sync
            if !plan.segments.isEmpty || episodes.count > 1 {
                HStack(spacing: 8) {
                    if !plan.segments.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(Array(plan.segments.enumerated()), id: \.element.id) { idx, seg in
                                    let active = idx == min(selectedSegmentIndex, max(0, plan.segments.count - 1))
                                    Button {
                                        selectedSegmentIndex = idx
                                    } label: {
                                        Text(seg.title)
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(active ? CinemaTheme.obsidianBackground : CinemaTheme.secondaryText)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 5)
                                            .background(active ? CinemaTheme.amberGold : CinemaTheme.elevatedSurface)
                                            .clipShape(Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    } else {
                        Text("共 \(plan.totalCount) 集")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(CinemaTheme.secondaryText)
                        Spacer(minLength: 0)
                    }

                    if episodes.count > 1 {
                        Button {
                            isReversed.toggle()
                            selectedSegmentIndex = EpisodeGridLayoutCalculator.segmentIndex(
                                forOriginalEpisodeIndex: selectedEpisodeIndex,
                                totalCount: episodes.count,
                                reversed: isReversed
                            )
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: isReversed ? "arrow.up.arrow.down.circle.fill" : "arrow.up.arrow.down")
                                    .font(.caption)
                                Text(isReversed ? "倒序" : "正序")
                                    .font(.caption.weight(.medium))
                            }
                            .foregroundStyle(CinemaTheme.amberGold)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(CinemaTheme.amberGoldSoft)
                            .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            // Uniform-width 2/3/4 column grid (never uneven single-column vertical list)
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(plan.displayedEpisodes) { episode in
                    let isSelected = episode.index == selectedEpisodeIndex
                    Button {
                        onSelectEpisode(episode)
                    } label: {
                        Text(episode.name)
                            .font(.subheadline.weight(isSelected ? .semibold : .regular))
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .frame(maxWidth: .infinity)
                            .frame(height: 38)
                            .padding(.horizontal, 8)
                            .foregroundStyle(isSelected ? CinemaTheme.obsidianBackground : CinemaTheme.primaryText)
                            .background(isSelected ? CinemaTheme.amberGold : CinemaTheme.elevatedSurface)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .stroke(isSelected ? CinemaTheme.amberGold : CinemaTheme.subtleBorder, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}
