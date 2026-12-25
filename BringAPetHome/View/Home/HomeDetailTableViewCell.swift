//
//  HomeDetailTableViewCell.swift
//  BringAPetHome
//
//  Created by Ting on 2022/6/16.
//

import UIKit

protocol HomeDetailTableViewCellDelegate: AnyObject {
    func heartButtonTapped(in cell: HomeDetailTableViewCell)
    func phoneButtonTapped(in cell: HomeDetailTableViewCell)
    func addressButtonTapped()
}

class HomeDetailTableViewCell: UITableViewCell {
    weak var delegate: HomeDetailTableViewCellDelegate?
  
    @IBOutlet weak var statusLabel: UILabel!
    @IBOutlet weak var sexLabel: UILabel!
    @IBOutlet weak var animalIdLabel: UILabel!
    @IBOutlet weak var placeLabel: UILabel!
    @IBOutlet weak var kindLabel: UILabel!
    @IBOutlet weak var areaPkidLabel: UILabel!
    @IBOutlet weak var bodytypeLabel: UILabel!
    @IBOutlet weak var colourLabel: UILabel!
    @IBOutlet weak var ageLabel: UILabel!
    @IBOutlet weak var remarkLabel: UILabel!
    @IBOutlet weak var opendateLabel: UILabel!
    @IBOutlet weak var albumFileImageView: UIImageView!
    @IBOutlet weak var animalVarietyLabel: UILabel!
    @IBOutlet weak var animalSterilizationLabel: UILabel!
    @IBOutlet weak var cDateLabel: UILabel!
    @IBOutlet private weak var contactStack: UIStackView!

    private let shelterNameLabel = UILabel()
    private let phoneButton = UIButton(type: .system)
    private let phoneMessageLabel = UILabel()
    private let addressButton = UIButton(type: .system)
    private let addressMessageLabel = UILabel()

    private var heartButton = UIButton(type: .system)
    static let reuseIdentifier = "\(HomeDetailTableViewCell.self)"
    
    override func awakeFromNib() {
        super.awakeFromNib()
        selectionStyle = .none
        setupContactStack()
        heartButton = makeTabButton(imageName: "Group 55-1", unselectedImageName: "Group 56-1")
        heartButton.addTarget(self, action: #selector(heartButtonTapped), for: .touchUpInside)
        heartButton.accessibilityLabel = "收藏"
        contentView.addSubview(heartButton)
        heartButton.anchor(
            bottom: albumFileImageView.bottomAnchor,
            trailing: albumFileImageView.trailingAnchor,
            padding: .init(top: 0, left: 0, bottom: 32, right: 32),
            width: 44, height: 44
        )
    }

    func setFavorite(_ isFavorite: Bool) {
        heartButton.isSelected = isFavorite
        heartButton.accessibilityValue = isFavorite ? "已收藏" : "未收藏"
    }

    func configureContact(name: String?, phone: String?, address: String?, canCall: Bool) {
        shelterNameLabel.text = name ?? "未提供收容所名稱"

        var phoneConfiguration = phoneButton.configuration
        phoneConfiguration?.title = canCall ? "致電收容所" : "複製電話"
        phoneConfiguration?.subtitle = phone
        phoneConfiguration?.image = UIImage(systemName: canCall ? "phone.fill" : "doc.on.doc")
        phoneButton.configuration = phoneConfiguration
        phoneButton.accessibilityLabel = phoneConfiguration?.title
        phoneButton.accessibilityValue = phone
        phoneButton.isHidden = phone == nil
        phoneMessageLabel.text = "未提供收容所電話"
        phoneMessageLabel.isHidden = phone != nil

        var addressConfiguration = addressButton.configuration
        addressConfiguration?.title = address
        addressButton.configuration = addressConfiguration
        addressButton.accessibilityValue = address
        addressButton.isHidden = address == nil
        addressMessageLabel.isHidden = address != nil
    }

    func showPhoneCopied() {
        phoneMessageLabel.text = "已複製電話"
        phoneMessageLabel.isHidden = false
        UIAccessibility.post(notification: .announcement, argument: phoneMessageLabel.text)
    }

    private func setupContactStack() {
        setupContactLabel(shelterNameLabel, style: .title3, color: .label)
        shelterNameLabel.accessibilityTraits.insert(.header)
        setupContactLabel(phoneMessageLabel, style: .subheadline, color: .secondaryLabel)
        setupContactLabel(addressMessageLabel, style: .subheadline, color: .secondaryLabel)
        addressMessageLabel.text = "未提供收容所地址"

        var phoneConfiguration = UIButton.Configuration.filled()
        phoneConfiguration.baseBackgroundColor = UIColor(named: "HoneyYellow")
        phoneConfiguration.baseForegroundColor = UIColor(named: "RichBlack")
        setupContactButton(phoneButton, configuration: phoneConfiguration, style: .headline)
        phoneButton.addTarget(self, action: #selector(phoneButtonTapped), for: .touchUpInside)

        var addressConfiguration = UIButton.Configuration.gray()
        addressConfiguration.baseForegroundColor = .label
        addressConfiguration.image = UIImage(systemName: "map")
        setupContactButton(addressButton, configuration: addressConfiguration, style: .body)
        addressButton.contentHorizontalAlignment = .leading
        addressButton.accessibilityLabel = "在地圖查看收容所地址"
        addressButton.addTarget(self, action: #selector(addressButtonTapped), for: .touchUpInside)

        [shelterNameLabel, phoneButton, phoneMessageLabel, addressButton, addressMessageLabel].forEach {
            contactStack.addArrangedSubview($0)
        }
    }

    private func setupContactLabel(_ label: UILabel, style: UIFont.TextStyle, color: UIColor) {
        label.font = .preferredFont(forTextStyle: style)
        label.adjustsFontForContentSizeCategory = true
        label.numberOfLines = 0
        label.textColor = color
    }

    private func setupContactButton(
        _ button: UIButton,
        configuration: UIButton.Configuration,
        style: UIFont.TextStyle
    ) {
        var configuration = configuration
        configuration.cornerStyle = .medium
        configuration.contentInsets = .init(top: 10, leading: 14, bottom: 10, trailing: 14)
        configuration.imagePadding = 10
        configuration.preferredSymbolConfigurationForImage = .init(pointSize: 20)
        configuration.titleLineBreakMode = .byWordWrapping
        configuration.subtitleLineBreakMode = .byWordWrapping
        configuration.titleTextAttributesTransformer = .init { [weak button] attributes in
            var attributes = attributes
            attributes.font = .preferredFont(forTextStyle: style, compatibleWith: button?.traitCollection)
            return attributes
        }
        button.configuration = configuration
        button.titleLabel?.numberOfLines = 0
        button.titleLabel?.adjustsFontForContentSizeCategory = true
        let minimumHeight = button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44)
        minimumHeight.priority = .defaultHigh
        minimumHeight.isActive = true
    }

    private func makeTabButton(imageName: String, unselectedImageName: String) -> UIButton {
        let button = UIButton(type: .custom)
        button.setImage(UIImage(named: imageName), for: .selected)
        button.setImage(UIImage(named: unselectedImageName), for: .normal)
        button.imageView?.contentMode = .scaleAspectFit
        return button
    }
    
    // MARK: - Action
    @objc private func heartButtonTapped() {
        delegate?.heartButtonTapped(in: self)
    }

    @objc private func phoneButtonTapped() {
        delegate?.phoneButtonTapped(in: self)
    }

    @objc private func addressButtonTapped() {
        delegate?.addressButtonTapped()
    }
}
