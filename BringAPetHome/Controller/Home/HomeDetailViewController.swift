//
//  HomeDetailViewController.swift
//  BringAPetHome
//
//  Created by Ting on 2022/6/15.
//

import UIKit
import Kingfisher

class HomeDetailViewController: UIViewController {

    @IBOutlet weak var tableView: UITableView!
    @IBOutlet weak var backButton: UIButton!

    private let shareButton = UIButton(type: .system)

    var pet: AnimalData?
    var placeholderImage: UIImage?
    private var isFavorite = false

    private var shelterPhone: String? { contactText(pet?.shelterTel) }
    private var shelterAddress: String? { contactText(pet?.shelterAddress) }

    private var callablePhoneURL: URL? {
        guard let shelterPhone else { return nil }
        let number = shelterPhone.replacingOccurrences(of: #"[()\s-]"#, with: "", options: .regularExpression)
        guard number.range(of: #"^\+?[0-9]{7,15}$"#, options: .regularExpression) != nil else { return nil }
        return URL(string: "tel:\(number)")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.dataSource = self
        tableView.contentInsetAdjustmentBehavior = .never
        tableView.selfSizingInvalidation = .enabledIncludingConstraints
        isFavorite = FavoriteStore.shared.isFavorite(id: pet?.animalId ?? 0)
        setupTopActions()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        self.tabBarController?.tabBar.isHidden = true
        self.navigationController?.setNavigationBarHidden(true, animated: animated)
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        self.tabBarController?.tabBar.isHidden = false // 下一頁出現 TabBar
        self.navigationController?.setNavigationBarHidden(false, animated: animated)
    }

    @IBAction func backButton(_ sender: Any) {
        navigationController?.popViewController(animated: true)
    }

    @objc private func shareInfoButton(_ sender: UIButton) {
        guard let pet else { return }
        let items = AnimalShareContentBuilder.activityItems(for: pet)
        let activity = UIActivityViewController(activityItems: items, applicationActivities: nil)
        activity.popoverPresentationController?.sourceView = sender
        activity.popoverPresentationController?.sourceRect = sender.bounds
        present(activity, animated: true)
    }

    private func setupTopActions() {
        backButton.configuration = topActionConfiguration(symbol: "chevron.backward")
        backButton.accessibilityLabel = "返回"
        shareButton.configuration = topActionConfiguration(symbol: "square.and.arrow.up")
        shareButton.accessibilityLabel = "分享"
        shareButton.isHidden = pet == nil
        shareButton.addTarget(self, action: #selector(shareInfoButton), for: .touchUpInside)
        view.addSubview(shareButton)
        shareButton.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            shareButton.topAnchor.constraint(equalTo: backButton.topAnchor),
            shareButton.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -20),
            shareButton.widthAnchor.constraint(equalToConstant: 44),
            shareButton.heightAnchor.constraint(equalToConstant: 44)
        ])
        view.accessibilityElements = [backButton as UIButton, shareButton, tableView as UITableView]
    }

    private func topActionConfiguration(symbol: String) -> UIButton.Configuration {
        var configuration = UIButton.Configuration.filled()
        configuration.image = UIImage(systemName: symbol)
        configuration.preferredSymbolConfigurationForImage = .init(pointSize: 18, weight: .semibold)
        configuration.baseBackgroundColor = UIColor.black.withAlphaComponent(0.65)
        configuration.baseForegroundColor = .white
        configuration.cornerStyle = .capsule
        configuration.contentInsets = .zero
        return configuration
    }

    private func contactText(_ value: String?) -> String? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !value.isEmpty else { return nil }
        return value
    }
}

extension HomeDetailViewController: UITableViewDataSource {
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        2
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if indexPath.row == 1 { return makeAttributionCell() }
        let reuseID = HomeDetailTableViewCell.reuseIdentifier
        guard let cell = tableView.dequeueReusableCell(withIdentifier: reuseID, for: indexPath)
              as? HomeDetailTableViewCell else { return UITableViewCell() }
        cell.setFavorite(isFavorite)
        cell.delegate = self
        cell.albumFileImageView.kf.setImage(
            with: pet?.photoURL,
            placeholder: placeholderImage ?? UIImage(named: "dketch-4"),
            options: [
                .cacheOriginalImage,
                .loadDiskFileSynchronously,
                // 與首頁一致：全域 downloadTimeout 已降為 10 秒，需搭配重試避免弱網下大圖載入失敗
                .retryStrategy(DelayRetryStrategy(maxRetryCount: 2, retryInterval: .seconds(1)))
            ]
        )
        cell.albumFileImageView.contentMode = .scaleAspectFill
        cell.configureContact(
            name: contactText(pet?.shelterName),
            phone: shelterPhone,
            address: shelterAddress,
            canCall: callablePhoneURL != nil
        )
        cell.sexLabel.text = "性別：\( ShelterManager.shared.sexCh(sex: pet?.sex ?? ""))"
        cell.ageLabel.text = "年齡：\(ShelterManager.shared.ageCh(age: pet?.age ?? ""))"
        cell.animalIdLabel.text = "流水編號：\(pet?.animalId ?? 0)"
        let bodytype = ShelterManager.shared.bodytypeCh(bodytype: pet?.bodytype ?? "")
        cell.bodytypeLabel.text = "品種：\(bodytype)\(pet?.animalVariety ?? "")"
        cell.colourLabel.text = "毛色：\(String(describing: pet?.colour ?? ""))"
        cell.remarkLabel.text = "備註： \(String(describing: pet?.remark ?? ""))"
        cell.opendateLabel.text = "開放認養時間：\(String(describing: pet?.opendate ?? ""))"
        let sterilization = ShelterManager.shared.sterilization(sterilization: pet?.animalSterilization ?? "")
        cell.animalSterilizationLabel.text = "是否絕育：\(sterilization)"
        return cell
    }

    private func makeAttributionCell() -> UITableViewCell {
        let cell = UITableViewCell()
        cell.selectionStyle = .none
        let year = Calendar(identifier: .gregorian).component(.year, from: Date())
        var content = cell.defaultContentConfiguration()
        content.text = """
        資料來源：農業部 \(year) 年 動物認領養
        此開放資料依政府資料開放授權條款 (Open Government Data License) 進行公眾釋出，使用者於遵守本條款各項規定之前提下，得利用之。
        政府資料開放授權條款：https://data.gov.tw/license
        """
        content.textProperties.font = .preferredFont(forTextStyle: .footnote)
        content.textProperties.adjustsFontForContentSizeCategory = true
        content.textProperties.color = .label
        content.textProperties.numberOfLines = 0
        content.textProperties.lineBreakMode = .byWordWrapping
        content.directionalLayoutMargins = .init(top: 16, leading: 30, bottom: 36, trailing: 30)
        cell.contentConfiguration = content
        return cell
    }
}

extension HomeDetailViewController: HomeDetailTableViewCellDelegate {

    func phoneButtonTapped(in cell: HomeDetailTableViewCell) {
        guard let phone = shelterPhone else { return }
        guard let url = callablePhoneURL else {
            copyPhone(phone, in: cell)
            return
        }
        UIApplication.shared.open(url) { [weak self, weak cell] opened in
            guard !opened, let self, let cell else { return }
            let alert = UIAlertController(title: "無法撥號", message: phone, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "複製電話", style: .default) { [weak self, weak cell] _ in
                guard let cell else { return }
                self?.copyPhone(phone, in: cell)
            })
            alert.addAction(UIAlertAction(title: "取消", style: .cancel))
            self.present(alert, animated: true)
        }
    }

    func addressButtonTapped() {
        guard let shelterAddress,
              let map = storyboard?.instantiateViewController(withIdentifier: "MapViewController")
              as? MapViewController else { return }
        map.address = shelterAddress
        navigationController?.pushViewController(map, animated: true)
    }

    private func copyPhone(_ phone: String, in cell: HomeDetailTableViewCell) {
        UIPasteboard.general.string = phone
        cell.showPhoneCopied()
    }

    func heartButtonTapped(in cell: HomeDetailTableViewCell) {
        if isFavorite {
            let animalId = pet?.animalId ?? 0
            guard FavoriteStore.shared.remove(id: animalId) else { return }

            // 刪除對應的圖片檔案
            let documentsDirectory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
            let imageUrl = documentsDirectory.appendingPathComponent("\(animalId)").appendingPathExtension("jpg")
            try? FileManager.default.removeItem(at: imageUrl)

            isFavorite = false
            cell.setFavorite(false)
        } else {
            guard let pet = pet else { return }
            isFavorite = true
            cell.setFavorite(true)

            let imageData = cell.albumFileImageView.image?.jpegData(compressionQuality: 0.5)
            let documentsDirectory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
            let imageUrl = documentsDirectory.appendingPathComponent("\(pet.animalId)").appendingPathExtension("jpg")
            try? imageData?.write(to: imageUrl)
            FavoriteStore.shared.add(pet)
        }
    }
}
