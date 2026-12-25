//
//  ViewController.swift
//  BringAPetHome
//
//  Created by Ting on 2022/6/14.
//

import UIKit
import Kingfisher
import Lottie
import MJRefresh

class HomeViewController: UIViewController {

    let header = MJRefreshStateHeader()
    private let initialPageSize = 20
    private let estimatedVisibleCellCount = 18
    private let pageSize = 50
    private var skip: Int = 0
    private var isFetching = false
    private var requestID = UUID()
    private var hasMoreData = true
    private var awaitingRetry = false
    private var currentFilter: Filter?
    private let filterScrollView = UIScrollView()
    private let filterStrip = UIStackView()
    private let inlineStatus = HomeListingStatusView(inline: true)
    private let emptyStatus = HomeListingStatusView()
    private var imagePrefetchers: [ImagePrefetcher] = []
    private var delayedBackgroundFetch: DispatchWorkItem?
    private lazy var loadingAnimationView: LottieAnimationView = {
        let animationView = LottieAnimationView(name: "lf30_editor_wgvv5jrs")
        animationView.frame = CGRect(x: 0, y: 0, width: 150, height: 120)
        animationView.center = self.view.center
        animationView.contentMode = .scaleAspectFill
        animationView.isHidden = true
        return animationView
    }()
    var animalDatas = [AnimalData]()
    var loadAnimals: (Int, Int, Filter?, @escaping (Result<[AnimalData]>) -> Void) -> Void =
        ShelterManager.shared.fetchData
    
    @IBOutlet weak var collectionView: UICollectionView!
    
    override func viewDidLoad() {
        super.viewDidLoad()
        collectionView.delegate = self
        collectionView.dataSource = self
        collectionView.prefetchDataSource = self
        collectionView.allowsSelection = true
        collectionView.alwaysBounceVertical = true
        
        collectionView.backgroundColor = UIColor(red: 244/255, green: 247/255, blue: 245/255, alpha: 1)
        collectionView.showsVerticalScrollIndicator = false
        
        setupListLayout()
        collectionView.register(HomeCollectionViewCell.self,
                                forCellWithReuseIdentifier: HomeCollectionViewCell.reuseIdentifier)
        
        view.addSubview(loadingAnimationView)
        setupMJRefresh()
        setupNavigationItem()
        fetchData(reset: true)
    }
    
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        updateNavBarColor()
    }

    @objc func headerRefresh() {
        fetchData(reset: true)
    }

    private func fetchData(reset: Bool = false) {
        guard reset || (!isFetching && hasMoreData && !awaitingRetry) else { return }

        awaitingRetry = false
        inlineStatus.isHidden = true
        emptyStatus.isHidden = true
        delayedBackgroundFetch?.cancel()
        delayedBackgroundFetch = nil
        if reset {
            imagePrefetchers.forEach { $0.stop() }
            imagePrefetchers.removeAll()
        }

        let requestID = UUID()
        self.requestID = requestID
        let requestedSkip = reset ? 0 : skip
        let fetchCount = reset ? initialPageSize : pageSize
        isFetching = true
        if reset && animalDatas.isEmpty {
            loadingAnimationView.isHidden = false
            loadingAnimationView.play(fromFrame: 0, toFrame: 288, loopMode: .playOnce)
        }
        loadAnimals(requestedSkip, fetchCount, currentFilter) { [weak self] result in
            DispatchQueue.main.async {
                guard let self, self.requestID == requestID else { return }
                self.isFetching = false
                self.loadingAnimationView.stop()
                self.loadingAnimationView.isHidden = true
                self.collectionView.mj_header?.endRefreshing()

                switch result {
                case .success(let animals):
                    self.acceptPage(animals, reset: reset, requestedSkip: requestedSkip, fetchCount: fetchCount)
                    if reset && self.hasMoreData {
                        self.scheduleNextPage(after: requestID)
                    }
                case .failure:
                    self.showLoadFailure(reset: reset)
                }
            }
        }
    }

    private func acceptPage(_ animals: [AnimalData], reset: Bool, requestedSkip: Int, fetchCount: Int) {
        hasMoreData = animals.count >= fetchCount
        skip = requestedSkip + animals.count
        if reset {
            animalDatas = animals
            collectionView.reloadData()
            // 可見 cell 優先載圖，預抓後續圖片時避開前幾張。
            let remaining = animals.dropFirst(estimatedVisibleCellCount)
            prefetchImages(from: remaining.compactMap(\.photoURL))
        } else if !animals.isEmpty {
            let startIndex = animalDatas.count
            let indexPaths = (startIndex..<(startIndex + animals.count)).map {
                IndexPath(item: $0, section: 0)
            }
            collectionView.performBatchUpdates {
                animalDatas.append(contentsOf: animals)
                collectionView.insertItems(at: indexPaths)
            }
        }
        if animalDatas.isEmpty {
            emptyStatus.show(message: "沒有符合條件的動物", buttonTitle: "調整篩選") { [weak self] in
                self?.openFilter()
            }
        }
    }

    private func showLoadFailure(reset: Bool) {
        awaitingRetry = true
        let noAnimals = animalDatas.isEmpty
        let status = noAnimals ? emptyStatus : inlineStatus
        let message = noAnimals ? "暫時載不到收容所資料" : (reset ? "重新整理失敗" : "載入更多失敗")
        status.show(message: message, buttonTitle: "重試") { [weak self] in
            self?.awaitingRetry = false
            self?.fetchData(reset: reset)
        }
    }

    private func scheduleNextPage(after requestID: UUID) {
        guard currentFilter != nil else {
            fetchData()
            return
        }

        // 先讓畫面上的照片開始下載，再預抓篩選結果的下一頁。
        let workItem = DispatchWorkItem { [weak self] in
            guard let self, self.requestID == requestID else { return }
            self.fetchData()
        }
        delayedBackgroundFetch = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: workItem)
    }

    private func setupNavigationItem() {
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: "篩選",
            style: .plain,
            target: self,
            action: #selector(openFilter))
    }

    private func updateNavBarColor() {
        let barAppearance = UINavigationBarAppearance()
        barAppearance.configureWithOpaqueBackground()
        barAppearance.backgroundColor = UIColor(named: "CulturedWhite")
        navigationController?.navigationBar.standardAppearance = barAppearance
        navigationController?.navigationBar.scrollEdgeAppearance = barAppearance
        navigationController?.navigationBar.compactAppearance = barAppearance
        navigationController?.navigationBar.compactScrollEdgeAppearance = barAppearance
    }

    private func prefetchImages(from urls: [URL]) {
        guard !urls.isEmpty else { return }
        let prefetcher = ImagePrefetcher(
            urls: urls,
            options: [
                .processor(HomeCollectionViewCell.thumbnailProcessor),
                .scaleFactor(UIScreen.main.scale),
                .backgroundDecode,
                .downloadPriority(URLSessionTask.lowPriority)
            ]
        )
        imagePrefetchers.append(prefetcher)
        prefetcher.start()
    }
    
    private func setupMJRefresh() {
        header.setRefreshingTarget(self, refreshingAction: #selector(self.headerRefresh))
        header.frame = CGRect(x: 0, y: 0, width: 80, height: 50)
        self.collectionView.mj_header = header
    }
}

// MARK: - 篩選列與列表版面
extension HomeViewController {
    private func setupListLayout() {
        filterScrollView.showsHorizontalScrollIndicator = false
        filterScrollView.contentInsetAdjustmentBehavior = .never
        filterScrollView.backgroundColor = .systemBackground
        filterStrip.translatesAutoresizingMaskIntoConstraints = false
        filterStrip.spacing = 8
        filterStrip.isLayoutMarginsRelativeArrangement = true
        filterStrip.directionalLayoutMargins = .init(top: 4, leading: 16, bottom: 4, trailing: 16)
        filterScrollView.addSubview(filterStrip)
        let listHeader = UIStackView(arrangedSubviews: [filterScrollView, inlineStatus])
        listHeader.axis = .vertical
        view.addSubview(listHeader)
        view.addSubview(emptyStatus)

        let safeArea = view.safeAreaLayoutGuide
        listHeader.anchor(top: safeArea.topAnchor, leading: safeArea.leadingAnchor, trailing: safeArea.trailingAnchor)
        emptyStatus.anchor(leading: safeArea.leadingAnchor, trailing: safeArea.trailingAnchor,
                           centerY: safeArea.centerYAnchor)
        let content = filterScrollView.contentLayoutGuide
        let visibleHeight = filterScrollView.heightAnchor.constraint(equalTo: filterStrip.heightAnchor)
        visibleHeight.priority = .defaultHigh
        let storyboardConstraints = view.constraints.filter {
            ($0.firstItem as? UIView) === collectionView || ($0.secondItem as? UIView) === collectionView
        }
        NSLayoutConstraint.deactivate(storyboardConstraints)
        NSLayoutConstraint.activate([
            filterStrip.topAnchor.constraint(equalTo: content.topAnchor),
            filterStrip.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            filterStrip.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            filterStrip.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            visibleHeight,
            collectionView.topAnchor.constraint(equalTo: listHeader.bottomAnchor),
            collectionView.leadingAnchor.constraint(equalTo: safeArea.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: safeArea.trailingAnchor),
            collectionView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        renderAppliedFilters()
    }

    private func renderAppliedFilters() {
        filterStrip.arrangedSubviews.forEach { $0.removeFromSuperview() }
        if let currentFilter {
            let shelter = ShelterManager.shared
            addFilterButton(currentFilter.areaPkid.map { shelter.areaName(pkid: $0) }, removing: \.areaPkid)
            addFilterButton(currentFilter.kind, removing: \.kind)
            addFilterButton(currentFilter.sex.map { shelter.sexCh(sex: $0) }, removing: \.sex)
            addFilterButton(currentFilter.bodytype.map { shelter.bodytypeCh(bodytype: $0) }, removing: \.bodytype)
        }

        filterScrollView.isHidden = filterStrip.arrangedSubviews.isEmpty
    }

    private func addFilterButton<Value>(_ title: String?, removing keyPath: WritableKeyPath<Filter, Value?>) {
        guard let title, !title.isEmpty else { return }
        var configuration = UIButton.Configuration.filled()
        configuration.title = "\(title) ×"
        configuration.cornerStyle = .capsule
        configuration.baseBackgroundColor = .tertiarySystemFill
        configuration.baseForegroundColor = .label
        let button = UIButton(configuration: configuration)
        button.addAction(UIAction { [weak self] _ in
            guard let self, var filter = self.currentFilter else { return }
            filter[keyPath: keyPath] = nil
            self.applyFilter(filter)
        }, for: .touchUpInside)
        button.titleLabel?.adjustsFontForContentSizeCategory = true
        button.accessibilityLabel = "移除\(title)篩選條件"
        filterStrip.addArrangedSubview(button)
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        button.widthAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
    }

    @objc private func openFilter() {
        let storyboard = UIStoryboard(name: "Main", bundle: nil)
        guard let editor = storyboard.instantiateViewController(
            withIdentifier: "HomeFilterViewController") as? HomeFilterViewController else { return }
        editor.filter = currentFilter ?? Filter()
        editor.delegate = self
        editor.hidesBottomBarWhenPushed = true
        navigationController?.pushViewController(editor, animated: true)
    }

    private func applyFilter(_ filter: Filter) {
        let isEmpty = (filter.kind ?? "").isEmpty
            && (filter.sex ?? "").isEmpty
            && (filter.bodytype ?? "").isEmpty
            && filter.areaPkid == nil
        let newFilter = isEmpty ? nil : filter
        guard currentFilter != newFilter else { return }
        currentFilter = newFilter
        renderAppliedFilters()
        animalDatas.removeAll()
        collectionView.reloadData()
        let topOffset = CGPoint(x: 0, y: -collectionView.adjustedContentInset.top)
        collectionView.setContentOffset(topOffset, animated: false)
        fetchData(reset: true)
    }
}

extension HomeViewController: UICollectionViewDelegate, UICollectionViewDataSource {
    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        animalDatas.count
    }
    
    func collectionView(_ collectionView: UICollectionView,
                        cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        guard let cell = collectionView.dequeueReusableCell(withReuseIdentifier: HomeCollectionViewCell.reuseIdentifier,
                                                            for: indexPath) as? HomeCollectionViewCell
        else { return UICollectionViewCell() }
        let item = animalDatas[indexPath.item]
        let shelter = ShelterManager.shared
        cell.configure(photoURL: item.photoURL, kind: item.kind, area: shelter.areaName(pkid: item.areaPkid),
                       sex: item.sex, sexTitle: shelter.sexCh(sex: item.sex))
        cell.onAccessibilityActivate = { [weak self, weak cell] in
            self?.showDetails(for: item, placeholder: cell?.shelterImageView.image)
        }
        return cell
    }
    
    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        let cell = collectionView.cellForItem(at: indexPath) as? HomeCollectionViewCell
        showDetails(for: animalDatas[indexPath.item], placeholder: cell?.shelterImageView.image)
    }

    private func showDetails(for pet: AnimalData, placeholder: UIImage?) {
        let mainStoryboard = UIStoryboard(name: "Main", bundle: nil)
        guard let detailVC = mainStoryboard.instantiateViewController(
            withIdentifier: "HomeDetailViewController") as? HomeDetailViewController else { return }
        detailVC.pet = pet
        detailVC.placeholderImage = placeholder
        if let url = pet.photoURL {
            KingfisherManager.shared.retrieveImage(with: url, options: [.cacheOriginalImage]) { _ in }
        }
        self.navigationController?.pushViewController(detailVC, animated: true)
    }
    
    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        guard scrollView.contentSize.height > collectionView.frame.height else { return }
        if scrollView.contentSize.height - (scrollView.frame.size.height + scrollView.contentOffset.y) <= -10 {
            fetchData()
        }
    }
}

// MARK: - UICollectionViewDelegateFlowLayout
extension HomeViewController: UICollectionViewDelegateFlowLayout {
    func collectionView(_ collectionView: UICollectionView,
                        layout collectionViewLayout: UICollectionViewLayout,
                        sizeForItemAt indexPath: IndexPath) -> CGSize {
        let cellWidth = (collectionView.bounds.width - 32 - 15) / 2
        let cellHeight = cellWidth * 1.85
        
        return CGSize(width: cellWidth, height: cellHeight)
    }
    
    func collectionView(_ collectionView: UICollectionView,
                        layout collectionViewLayout: UICollectionViewLayout,
                        minimumLineSpacingForSectionAt section: Int) -> CGFloat {
        return 0
    }

    func collectionView(_ collectionView: UICollectionView,
                        layout collectionViewLayout: UICollectionViewLayout,
                        minimumInteritemSpacingForSectionAt section: Int) -> CGFloat {
        return 5
    }
    
    func collectionView(_ collectionView: UICollectionView,
                        layout collectionViewLayout: UICollectionViewLayout,
                        insetForSectionAt section: Int) -> UIEdgeInsets {
        return UIEdgeInsets(top: 24, left: 16, bottom: 24, right: 16)
    }
}

extension HomeViewController: HomeFilterViewControllerDelegate {
    func selectFilterViewController(_ controller: HomeFilterViewController, didSelect filter: Filter) {
        applyFilter(filter)
    }
}

extension HomeViewController: UICollectionViewDataSourcePrefetching {
    func collectionView(_ collectionView: UICollectionView, prefetchItemsAt indexPaths: [IndexPath]) {
        let urls = indexPaths.compactMap { indexPath -> URL? in
            guard animalDatas.indices.contains(indexPath.item) else { return nil }
            return animalDatas[indexPath.item].photoURL
        }
        prefetchImages(from: urls)
    }
}
