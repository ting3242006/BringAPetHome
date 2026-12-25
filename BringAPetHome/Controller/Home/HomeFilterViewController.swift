//
//  HomeFilterViewController.swift
//  BringAPetHome
//
//  Created by Ting on 2022/6/17.
//

import UIKit

protocol HomeFilterViewControllerDelegate: AnyObject {
    func selectFilterViewController(_ controller: HomeFilterViewController, didSelect filter: Filter)
}

class HomeFilterViewController: UIViewController {
    
    var filter = Filter()
    weak var delegate: HomeFilterViewControllerDelegate?
    
    @IBOutlet weak var filterButton: UIButton!
    @IBOutlet weak var dogButton: UIButton!
    @IBOutlet weak var catButton: UIButton!
    
    @IBOutlet weak var boyButton: UIButton!
    @IBOutlet weak var girlButton: UIButton!
    
    @IBOutlet weak var smallButton: UIButton!
    @IBOutlet weak var mediumButton: UIButton!
    @IBOutlet weak var bigButton: UIButton!
    
    private let locationButton = UIButton(type: .system)
    
    override func viewDidLoad() {
        super.viewDidLoad()
        setupControls()
        renderFilter()
    }

    @IBAction func selectDog(_ sender: Any) {
        filter.kind = filter.kind == "狗" ? nil : "狗"
        renderFilter()
    }

    @IBAction func selectCat(_ sender: Any) {
        filter.kind = filter.kind == "貓" ? nil : "貓"
        renderFilter()
    }

    @IBAction func selectBoy(_ sender: Any) {
        filter.sex = filter.sex == "M" ? nil : "M"
        renderFilter()
    }

    @IBAction func selectGirl(_ sender: Any) {
        filter.sex = filter.sex == "F" ? nil : "F"
        renderFilter()
    }

    @IBAction func selectSmall(_ sender: Any) {
        filter.bodytype = filter.bodytype == "SMALL" ? nil : "SMALL"
        renderFilter()
    }

    @IBAction func selectMedium(_ sender: Any) {
        filter.bodytype = filter.bodytype == "MEDIUM" ? nil : "MEDIUM"
        renderFilter()
    }

    @IBAction func selectBig(_ sender: Any) {
        filter.bodytype = filter.bodytype == "BIG" ? nil : "BIG"
        renderFilter()
    }

    @objc private func clearFilter() {
        filter = Filter()
        renderFilter()
    }

    @objc private func selectLocation() {
        let alert = UIAlertController(title: "選擇地區", message: nil, preferredStyle: .actionSheet)
        for pkid in 2...23 {
            let name = ShelterManager.shared.areaName(pkid: pkid)
            alert.addAction(UIAlertAction(title: name, style: .default) { [weak self] _ in
                self?.filter.areaPkid = pkid
                self?.renderFilter()
            })
        }
        if filter.areaPkid != nil {
            alert.addAction(UIAlertAction(title: "不限地區", style: .default) { [weak self] _ in
                self?.filter.areaPkid = nil
                self?.renderFilter()
            })
        }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.popoverPresentationController?.sourceView = locationButton
        alert.popoverPresentationController?.sourceRect = locationButton.bounds
        present(alert, animated: true)
    }

    @IBAction func sendFilterButton(_ sender: UIButton) {
        delegate?.selectFilterViewController(self, didSelect: filter)
        navigationController?.popViewController(animated: true)
    }

    private func renderFilter() {
        renderSelection(dogButton, isSelected: filter.kind == "狗")
        renderSelection(catButton, isSelected: filter.kind == "貓")
        renderSelection(boyButton, isSelected: filter.sex == "M")
        renderSelection(girlButton, isSelected: filter.sex == "F")
        renderSelection(smallButton, isSelected: filter.bodytype == "SMALL")
        renderSelection(mediumButton, isSelected: filter.bodytype == "MEDIUM")
        renderSelection(bigButton, isSelected: filter.bodytype == "BIG")

        let area = filter.areaPkid.map { ShelterManager.shared.areaName(pkid: $0) }
        locationButton.setTitle(area ?? "選擇地區", for: .normal)
        renderSelection(locationButton, isSelected: area != nil)
    }

    private func renderSelection(_ button: UIButton, isSelected: Bool) {
        button.isSelected = isSelected
        let accent = UIColor(named: "HoneyYellow") ?? .systemYellow
        button.layer.borderColor = (isSelected ? accent : .separator).cgColor
        button.layer.borderWidth = isSelected ? 2 : 1
        button.backgroundColor = isSelected ? accent.withAlphaComponent(0.18) : .systemBackground
        if isSelected {
            button.accessibilityTraits.insert(.selected)
        } else {
            button.accessibilityTraits.remove(.selected)
        }
    }

    private func setupControls() {
        let areaLabel = UILabel()
        areaLabel.text = "地區"
        areaLabel.font = .preferredFont(forTextStyle: .body)
        areaLabel.adjustsFontForContentSizeCategory = true
        areaLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(areaLabel)

        locationButton.translatesAutoresizingMaskIntoConstraints = false
        locationButton.tintColor = .label
        locationButton.addTarget(self, action: #selector(selectLocation), for: .touchUpInside)
        view.addSubview(locationButton)

        let bodyTypeStack = smallButton.superview ?? view!
        NSLayoutConstraint.activate([
            areaLabel.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 30),
            areaLabel.topAnchor.constraint(equalTo: bodyTypeStack.bottomAnchor, constant: 20),
            locationButton.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 30),
            locationButton.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -30),
            locationButton.topAnchor.constraint(equalTo: areaLabel.bottomAnchor, constant: 20),
            locationButton.heightAnchor.constraint(equalToConstant: 60)
        ])

        let options: [(UIButton, String)] = [
            (dogButton, "狗"), (catButton, "貓"), (boyButton, "男"), (girlButton, "女"),
            (smallButton, "小型"), (mediumButton, "中型"), (bigButton, "大型")
        ]
        for (button, label) in options {
            button.layer.cornerRadius = 15
            button.accessibilityLabel = label
        }
        locationButton.layer.cornerRadius = 15
        filterButton.configuration?.title = "套用"
        filterButton.configuration?.baseForegroundColor = UIColor(named: "RichBlack") ?? .black
        filterButton.layer.cornerRadius = 15
        filterButton.clipsToBounds = true

        navigationItem.title = "篩選"
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: "清除全部",
            style: .plain,
            target: self,
            action: #selector(clearFilter))
    }
}
