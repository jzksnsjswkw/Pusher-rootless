import UIKit

/// A cell that always has the two-label `.subtitle` layout.
///
/// The service list and the transfer picker use `UIListContentConfiguration`
/// on iOS 14+, where a plain registered `UITableViewCell` grows a detail label
/// on demand. On iOS 13 `contentConfiguration` does not exist and the labels
/// have to be filled directly, which only works on a `.subtitle` cell — a
/// `.default` cell's `detailTextLabel` is nil. Registering this class keeps one
/// cell class working on both sides of the availability split.
final class PusherSubtitleCell: UITableViewCell {
    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: .subtitle, reuseIdentifier: reuseIdentifier)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
}

/// Fills a subtitle row, using the modern content configuration where it exists.
///
/// `UIListContentConfiguration` arrived in iOS 14; the rootful build reaches
/// iOS 13, so the old label properties are the fallback there. Kept here rather
/// than repeated per table because every call site wants the same wording and
/// the same 29-point icon cap.
func configureSubtitleCell(
    _ cell: UITableViewCell,
    text: String?,
    detail: String?,
    detailColor: UIColor? = nil,
    image: UIImage?
) {
    if #available(iOS 14.0, *) {
        var content = UIListContentConfiguration.subtitleCell()
        content.text = text
        content.secondaryText = detail
        if let detailColor { content.secondaryTextProperties.color = detailColor }
        content.image = image
        content.imageProperties.maximumSize = CGSize(width: 29, height: 29)
        cell.contentConfiguration = content
    } else {
        cell.textLabel?.text = text
        cell.detailTextLabel?.text = detail
        cell.detailTextLabel?.textColor = detailColor ?? .secondaryLabel
        cell.imageView?.image = image
        cell.imageView?.contentMode = .scaleAspectFit
    }
}

/// Fills a plain (single-line) row with optional leading image.
func configureTextCell(_ cell: UITableViewCell, text: String?, image: UIImage? = nil) {
    if #available(iOS 14.0, *) {
        var content = UIListContentConfiguration.cell()
        content.text = text
        content.image = image
        cell.contentConfiguration = content
    } else {
        cell.textLabel?.text = text
        cell.imageView?.image = image
        cell.imageView?.contentMode = .scaleAspectFit
    }
}
