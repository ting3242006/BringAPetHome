//
//  HomeCollectionViewCell.swift
//  BringAPetHome
//
//  Created by Ting on 2022/6/15.
//

import UIKit
import Kingfisher

class HomeCollectionViewCell: UICollectionViewCell {
    
    static let reuseIdentifier = "\(HomeCollectionViewCell.self)"
    static let thumbnailProcessor = DownsamplingImageProcessor(size: CGSize(width: 170, height: 150))
    private static let missingPhotoText = "照片待補"
    
    let backgroundImageView = UIImageView()
    let shelterImageView = UIImageView()
    let sexLabel = UILabel()
    let placeLabel = UILabel()
    let colorLabel = UILabel()
    let sexImageView = UIImageView()
    private let photoPlaceholderLabel = UILabel()
    var onAccessibilityActivate: (() -> Void)?
    
    override init(frame: CGRect) {
        super.init(frame: frame)
        
        backgroundImageView.backgroundColor = .white
        sexLabel.font = .systemFont(ofSize: 12)
        sexLabel.textColor = .clear
        placeLabel.font = .systemFont(ofSize: 13)
        placeLabel.numberOfLines = 0
        placeLabel.textColor = UIColor(named: "DarkGreen")
        colorLabel.font = .systemFont(ofSize: 13)
        colorLabel.textColor = .systemGray
        
        contentView.addSubview(backgroundImageView)
        backgroundImageView.addSubview(shelterImageView)
        backgroundImageView.addSubview(sexLabel)
        backgroundImageView.addSubview(placeLabel)
        backgroundImageView.addSubview(sexImageView)
        backgroundImageView.addSubview(colorLabel)
        backgroundImageView.layer.cornerRadius = 10
        backgroundImageView.clipsToBounds = true
        backgroundImageView.anchor(top: contentView.topAnchor,
                                   leading: contentView.leadingAnchor,
                                   bottom: contentView.bottomAnchor,
                                   trailing: contentView.leadingAnchor,
                                   padding: .init(top: 5, left: -1, bottom: 5, right: 5), width: 170, height: 200)
        shelterImageView.anchor(top: backgroundImageView.topAnchor,
                                leading: backgroundImageView.leadingAnchor,
                                trailing: backgroundImageView.trailingAnchor,
                                padding: .init(top: 0, left: 0, bottom: 0, right: 0),
                                height: 150)
        sexLabel.anchor(top: shelterImageView.bottomAnchor,
                        leading: sexImageView.trailingAnchor,
                        padding: .init(top: 12, left: 10, bottom: 0, right: 0),
                        height: 22)
        placeLabel.anchor(top: shelterImageView.bottomAnchor,
                          trailing: backgroundImageView.trailingAnchor,
                          padding: .init(top: 12, left: 10, bottom: 0, right: 15),
                          height: 22)
        sexImageView.anchor(top: shelterImageView.bottomAnchor,
                            leading: shelterImageView.leadingAnchor,
                            padding: .init(top: 12, left: 10, bottom: 0, right: 0),
                            width: 22, height: 22)
        sexImageView.contentMode = .scaleAspectFit

        setupAppearance()
        setupPhotoPlaceholder()
        isAccessibilityElement = true
        accessibilityTraits = .button
    }

    private func setupAppearance() {
        shelterImageView.contentMode = .scaleAspectFill
        shelterImageView.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        shelterImageView.clipsToBounds = true
        layer.cornerRadius = 10
        layer.shadowColor = UIColor.lightGray.cgColor
        layer.shadowOffset = CGSize(width: 0, height: 5)
        layer.shadowRadius = 3
        layer.shadowOpacity = 0.3
        sexLabel.textColor = UIColor(named: "RichBlack")
        placeLabel.textColor = UIColor(named: "RichBlack")
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(photoURL: URL?, kind: String, area: String, sex: String, sexTitle: String) {
        shelterImageView.kf.setImage(
            with: photoURL,
            placeholder: UIImage(named: "dketch-4"),
            options: [
                .processor(Self.thumbnailProcessor),
                .scaleFactor(UIScreen.main.scale),
                .backgroundDecode,
                .downloadPriority(1.0),
                .retryStrategy(DelayRetryStrategy(maxRetryCount: 2, retryInterval: .seconds(1)))
            ]
        )
        sexLabel.text = sexTitle
        placeLabel.text = area
        let sexImageName: String
        switch sex {
        case "M": sexImageName = "BOY-1"
        case "F": sexImageName = "GIRL-1"
        default: sexImageName = "paws"
        }
        sexImageView.image = UIImage(named: sexImageName)
        photoPlaceholderLabel.isHidden = photoURL != nil
        let labelParts = [kind, area, sexTitle, photoURL == nil ? Self.missingPhotoText : ""]
        accessibilityLabel = labelParts.filter { !$0.isEmpty }.joined(separator: "，")
    }

    private func setupPhotoPlaceholder() {
        photoPlaceholderLabel.text = Self.missingPhotoText
        photoPlaceholderLabel.font = .preferredFont(forTextStyle: .caption1)
        photoPlaceholderLabel.adjustsFontForContentSizeCategory = true
        photoPlaceholderLabel.numberOfLines = 0
        photoPlaceholderLabel.textAlignment = .center
        photoPlaceholderLabel.textColor = .label
        photoPlaceholderLabel.backgroundColor = .secondarySystemBackground
        photoPlaceholderLabel.isHidden = true
        backgroundImageView.addSubview(photoPlaceholderLabel)
        photoPlaceholderLabel.anchor(
            leading: shelterImageView.leadingAnchor, bottom: shelterImageView.bottomAnchor,
            trailing: shelterImageView.trailingAnchor, padding: .init(top: 0, left: 0, bottom: 0, right: 0))
    }
    
    override func prepareForReuse() {
        super.prepareForReuse()
        shelterImageView.kf.cancelDownloadTask()
        shelterImageView.image = UIImage(named: "dketch-4")
        photoPlaceholderLabel.isHidden = true
        accessibilityLabel = nil
        onAccessibilityActivate = nil
    }

    override func accessibilityActivate() -> Bool {
        guard let onAccessibilityActivate else { return false }
        onAccessibilityActivate()
        return true
    }
}

final class HomeListingStatusView: UIView {
    private let messageLabel = UILabel()
    private let actionButton = UIButton(type: .system)
    private var action: (() -> Void)?

    init(inline: Bool = false) {
        super.init(frame: .zero)
        isHidden = true
        translatesAutoresizingMaskIntoConstraints = false
        backgroundColor = inline ? .secondarySystemBackground : .clear
        messageLabel.font = .preferredFont(forTextStyle: inline ? .subheadline : .headline)
        messageLabel.adjustsFontForContentSizeCategory = true
        messageLabel.numberOfLines = 0
        messageLabel.textAlignment = inline ? .natural : .center
        messageLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        var configuration = inline ? UIButton.Configuration.plain() : UIButton.Configuration.filled()
        configuration.baseForegroundColor = inline ? .label : (UIColor(named: "RichBlack") ?? .black)
        if !inline {
            configuration.baseBackgroundColor = UIColor(named: "HoneyYellow") ?? .systemYellow
        }
        actionButton.configuration = configuration
        actionButton.titleLabel?.adjustsFontForContentSizeCategory = true
        actionButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        actionButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        actionButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        actionButton.addAction(UIAction { [weak self] _ in self?.action?() }, for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [messageLabel, actionButton])
        stack.axis = inline ? .horizontal : .vertical
        stack.alignment = .center
        stack.spacing = 8
        addSubview(stack)
        stack.anchor(top: topAnchor, leading: leadingAnchor, trailing: trailingAnchor,
                     padding: .init(top: 4, left: 16, bottom: 0, right: 16))
        let bottom = stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4)
        bottom.priority = .defaultHigh // 讓 stack view 可收合隱藏的提示列。
        bottom.isActive = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func show(message: String, buttonTitle: String, action: @escaping () -> Void) {
        messageLabel.text = message
        actionButton.configuration?.title = buttonTitle
        self.action = action
        isHidden = false
    }
}
