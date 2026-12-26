// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright © 2026 Jia Liu

import AppKit

class ContentViewController: NSViewController {
    private var scrollView: NSScrollView!
    private var tableView: NSTableView!
    private var toolbarView: NSView!
    private var pageInfoLabel: NSTextField!
    private var prevButton: NSButton!
    private var nextButton: NSButton!
    private var addRowButton: NSButton!
    private var deleteRowButton: NSButton!

    private var currentTable: TableInfo?
    private var currentConnection: DatabaseConnection?
    private var queryResult: QueryResult?
    private var pageSize = 100
    private var currentOffset = 0
    private var totalRowCount: Int?
    private var canEdit: Bool = false
    private var primaryKeyColumns: [String] = []
    private var rowIdentifiers: [[String: Any]] = []
    private var sortColumn: String?
    private var sortAscending: Bool = true
    private var pendingNewRowIndex: Int?  // Track pending new row in UI (not yet saved to DB)
    private var isLocatingRow = false     // Prevent interference with user selection

    // Database overview mode
    private var isOverviewMode = false
    private var overviewTables: [TableInfo] = []
    var onTableDoubleClicked: ((TableInfo) -> Void)?

    override func loadView() {
        view = NSView()

        let containerStack = NSStackView()
        containerStack.orientation = .vertical
        containerStack.translatesAutoresizingMaskIntoConstraints = false
        containerStack.spacing = 0
        view.addSubview(containerStack)

        NSLayoutConstraint.activate([
            containerStack.topAnchor.constraint(equalTo: view.topAnchor),
            containerStack.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            containerStack.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            containerStack.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])

        // Toolbar
        toolbarView = NSView()
        toolbarView.translatesAutoresizingMaskIntoConstraints = false
        toolbarView.wantsLayer = true

        let toolbarStack = NSStackView()
        toolbarStack.orientation = .horizontal
        toolbarStack.translatesAutoresizingMaskIntoConstraints = false
        toolbarStack.spacing = 8
        toolbarStack.edgeInsets = NSEdgeInsets(top: 4, left: 8, bottom: 4, right: 8)
        toolbarView.addSubview(toolbarStack)

        NSLayoutConstraint.activate([
            toolbarStack.topAnchor.constraint(equalTo: toolbarView.topAnchor),
            toolbarStack.leadingAnchor.constraint(equalTo: toolbarView.leadingAnchor),
            toolbarStack.trailingAnchor.constraint(equalTo: toolbarView.trailingAnchor),
            toolbarStack.bottomAnchor.constraint(equalTo: toolbarView.bottomAnchor)
        ])

        prevButton = NSButton(title: L("table.previous"), target: self, action: #selector(previousPage))
        prevButton.isEnabled = false

        nextButton = NSButton(title: L("table.next"), target: self, action: #selector(nextPage))
        nextButton.isEnabled = false

        pageInfoLabel = NSTextField(labelWithString: L("table.noData"))
        pageInfoLabel.alignment = .center

        let spacer = NSView()
        spacer.translatesAutoresizingMaskIntoConstraints = false

        addRowButton = NSButton(title: "+", target: self, action: #selector(addRow))
        addRowButton.isEnabled = false
        addRowButton.bezelStyle = .rounded

        deleteRowButton = NSButton(title: "-", target: self, action: #selector(deleteRow))
        deleteRowButton.isEnabled = false
        deleteRowButton.bezelStyle = .rounded

        toolbarStack.addArrangedSubview(addRowButton)
        toolbarStack.addArrangedSubview(deleteRowButton)
        toolbarStack.addArrangedSubview(spacer)
        toolbarStack.addArrangedSubview(prevButton)
        toolbarStack.addArrangedSubview(pageInfoLabel)
        toolbarStack.addArrangedSubview(nextButton)

        containerStack.addArrangedSubview(toolbarView)

        // Data grid
        scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.borderType = .noBorder

        tableView = NSTableView()
        tableView.style = .fullWidth
        tableView.allowsColumnReordering = true
        tableView.allowsColumnResizing = true
        tableView.allowsColumnSelection = false
        tableView.allowsEmptySelection = true
        tableView.allowsMultipleSelection = true
        tableView.usesAlternatingRowBackgroundColors = true
        tableView.target = self
        tableView.doubleAction = #selector(tableViewDoubleClicked)

        tableView.dataSource = self
        tableView.delegate = self

        // Setup context menu
        tableView.menu = NSMenu()
        tableView.menu?.delegate = self

        scrollView.documentView = tableView
        containerStack.addArrangedSubview(scrollView)

        NSLayoutConstraint.activate([
            toolbarView.heightAnchor.constraint(equalToConstant: 32)
        ])
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.wantsLayer = true
        showEmptyState()
        setupKeyboardShortcut()
        setupLanguageObserver()
    }

    private func setupLanguageObserver() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(languageDidChange),
            name: .languageChanged,
            object: nil
        )
    }

    @objc private func languageDidChange() {
        prevButton.title = L("table.previous")
        nextButton.title = L("table.next")
        updatePageInfo()
    }

    private func setupKeyboardShortcut() {
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self = self else { return event }

            // Cmd+Delete
            if event.modifierFlags.contains(.command) && event.keyCode == 51 {
                if !self.tableView.selectedRowIndexes.isEmpty {
                    self.deleteRow()
                    return nil
                }
            }

            return event
        }
    }

    func displayTable(_ tableInfo: TableInfo?) {
        currentTable = tableInfo
        currentOffset = 0
        isOverviewMode = false

        guard let tableInfo = tableInfo else {
            showEmptyState()
            return
        }

        checkEditability(tableInfo: tableInfo)
        loadTableData(tableInfo: tableInfo)
        loadRowCount(tableInfo: tableInfo)
    }

    func displayDatabaseOverview(_ connection: DatabaseConnection) {
        isOverviewMode = true
        currentTable = nil
        currentConnection = connection
        toolbarView.isHidden = true

        do {
            overviewTables = try connection.getTables()
            updateOverviewTableView()
        } catch {
            showError(message: error.localizedDescription)
        }
    }

    func refresh() {
        if let table = currentTable {
            loadTableData(tableInfo: table)
            loadRowCount(tableInfo: table)
        }
    }

    func getCurrentQueryResult() -> QueryResult? {
        guard let result = queryResult,
              let columns = queryResult?.columns else { return nil }

        // Create a new result without the hidden rowid column
        let startColumn = primaryKeyColumns.isEmpty ? 1 : 0
        let visibleColumns = Array(columns[startColumn...])
        var visibleRows: [[Any?]] = []

        for row in result.rows {
            visibleRows.append(Array(row[startColumn...]))
        }

        return QueryResult(columns: visibleColumns, rows: visibleRows, error: nil)
    }

    func getCurrentTableName() -> String? {
        return currentTable?.name
    }

    private func checkEditability(tableInfo: TableInfo) {
        guard let connection = DatabaseManager.shared.connections.first(where: { $0.isConnected() }) else {
            canEdit = false
            addRowButton?.isEnabled = false
            deleteRowButton?.isEnabled = false
            return
        }

        do {
            canEdit = try connection.canEditTable(tableInfo.name)
            if canEdit {
                primaryKeyColumns = try connection.getPrimaryKeyColumns(for: tableInfo.name)
            }
            addRowButton?.isEnabled = canEdit
            deleteRowButton?.isEnabled = canEdit
        } catch {
            canEdit = false
            primaryKeyColumns = []
            addRowButton?.isEnabled = false
            deleteRowButton?.isEnabled = false
        }
    }

    private func loadTableData(tableInfo: TableInfo) {
        if let connection = DatabaseManager.shared.connections.first(where: { $0.isConnected() }) {
            currentConnection = connection

            // Build query with rowid if available
            var sql: String
            let orderClause: String
            if let sortCol = sortColumn {
                orderClause = " ORDER BY \(sortCol) \(sortAscending ? "ASC" : "DESC")"
            } else {
                orderClause = ""
            }

            if primaryKeyColumns.isEmpty {
                sql = "SELECT rowid, * FROM \(tableInfo.name)\(orderClause) LIMIT \(pageSize) OFFSET \(currentOffset)"
            } else {
                sql = "SELECT * FROM \(tableInfo.name)\(orderClause) LIMIT \(pageSize) OFFSET \(currentOffset)"
            }

            if let result = try? connection.executeQuery(sql) {
                queryResult = result
                extractRowIdentifiers(result: result)
                DispatchQueue.main.async {
                    self.updateTableView()
                    self.updatePageInfo()
                }
            }
        }
    }

    private func extractRowIdentifiers(result: QueryResult) {
        rowIdentifiers = []

        if primaryKeyColumns.isEmpty {
            // Use rowid from first column
            for row in result.rows {
                if let rowid = row.first {
                    rowIdentifiers.append(["rowid": rowid ?? 0])
                }
            }
        } else {
            // Extract primary key values
            for row in result.rows {
                var identifier: [String: Any] = [:]
                for (index, col) in result.columns.enumerated() {
                    if primaryKeyColumns.contains(col) {
                        identifier[col] = row[index] ?? ""
                    }
                }
                rowIdentifiers.append(identifier)
            }
        }
    }

    private func loadRowCount(tableInfo: TableInfo) {
        guard let connection = currentConnection else { return }

        DispatchQueue.global().async {
            let sql = "SELECT COUNT(*) FROM \(tableInfo.name)"
            if let result = try? connection.executeQuery(sql),
               let count = result.rows.first?.first as? Int64 {
                DispatchQueue.main.async {
                    self.totalRowCount = Int(count)
                    self.updatePageInfo()
                }
            }
        }
    }

    private func updateTableView() {
        while tableView.tableColumns.count > 0 {
            tableView.removeTableColumn(tableView.tableColumns[0])
        }

        guard let result = queryResult, result.columns.count > 0 else { return }

        let startColumn = primaryKeyColumns.isEmpty ? 1 : 0

        guard startColumn < result.columns.count else {
            // No columns to display after skipping primary key column
            tableView.reloadData()
            return
        }

        for index in startColumn..<result.columns.count {
            let columnName = result.columns[index]
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("col_\(index)"))
            column.title = columnName
            column.minWidth = 80
            column.maxWidth = 400
            column.width = 150
            tableView.addTableColumn(column)
        }

        tableView.reloadData()

        // Restore sort indicator
        restoreSortIndicator()

        // Auto-size columns based on content
        DispatchQueue.main.async {
            self.autoSizeColumns()
        }
    }

    private func restoreSortIndicator() {
        guard let result = queryResult, let sortColumn = sortColumn else { return }

        for (index, columnName) in result.columns.enumerated() {
            if columnName == sortColumn {
                let column = tableView.tableColumns.first { $0.identifier.rawValue == "col_\(index)" }
                if let column = column {
                    let sortImage: NSImage?
                    if sortAscending {
                        sortImage = NSImage(systemSymbolName: "chevron.up", accessibilityDescription: "Ascending")
                    } else {
                        sortImage = NSImage(systemSymbolName: "chevron.down", accessibilityDescription: "Descending")
                    }
                    tableView.setIndicatorImage(sortImage, in: column)
                }
                break
            }
        }
    }

    private func autoSizeColumns() {
        let maxWidth: CGFloat = 400
        let padding: CGFloat = 20

        for column in tableView.tableColumns {
            var maxColumnWidth: CGFloat = 0

            // Check header width
            let headerWidth = (column.title as NSString).size(withAttributes: [.font: NSFont.boldSystemFont(ofSize: 13)]).width + padding
            maxColumnWidth = max(maxColumnWidth, headerWidth)

            // Check first 50 rows for content width
            let rowsToCheck = min(50, queryResult?.rows.count ?? 0)
            for row in 0..<rowsToCheck {
                guard let result = queryResult, row < result.rows.count else { break }
                let columnIndex = Int(column.identifier.rawValue.dropFirst(4)) ?? 0
                guard columnIndex < result.columns.count else { break }

                let value = result.rows[row][columnIndex]
                let valueString = value != nil ? String(describing: value!) : "NULL"
                let valueWidth = (valueString as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 13)]).width + padding
                maxColumnWidth = max(maxColumnWidth, valueWidth)
            }

            // Apply max width limit
            column.width = min(maxColumnWidth, maxWidth)
        }
    }

    private func updatePageInfo() {
        guard queryResult != nil else {
            pageInfoLabel.stringValue = L("table.noData")
            prevButton.isEnabled = false
            nextButton.isEnabled = false
            return
        }

        let startRow = currentOffset + 1
        let endRow = currentOffset + (queryResult?.rows.count ?? 0)

        if let total = totalRowCount {
            pageInfoLabel.stringValue = "\(startRow)-\(endRow) of \(total)"
        } else {
            pageInfoLabel.stringValue = "\(startRow)-\(endRow)"
        }

        prevButton.isEnabled = currentOffset > 0
        nextButton.isEnabled = (totalRowCount == nil) || (endRow < totalRowCount!)
    }

    private func showEmptyState() {
        while tableView.tableColumns.count > 0 {
            tableView.removeTableColumn(tableView.tableColumns[0])
        }
        queryResult = nil
        totalRowCount = nil
        canEdit = false
        primaryKeyColumns = []
        rowIdentifiers = []
        toolbarView.isHidden = false
        tableView.reloadData()
        updatePageInfo()
    }

    private func updateOverviewTableView() {
        while tableView.tableColumns.count > 0 {
            tableView.removeTableColumn(tableView.tableColumns[0])
        }

        // Add columns for table overview
        let nameColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("name"))
        nameColumn.title = L("overview.name")
        nameColumn.minWidth = 100
        tableView.addTableColumn(nameColumn)

        let typeColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("type"))
        typeColumn.title = L("overview.type")
        typeColumn.minWidth = 80
        tableView.addTableColumn(typeColumn)

        let rowsColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("rows"))
        rowsColumn.title = L("overview.rows")
        rowsColumn.minWidth = 60
        tableView.addTableColumn(rowsColumn)

        tableView.reloadData()
    }

    @objc private func tableViewDoubleClicked() {
        if isOverviewMode {
            let row = tableView.clickedRow
            guard row >= 0 && row < overviewTables.count else { return }
            let tableInfo = overviewTables[row]
            onTableDoubleClicked?(tableInfo)
        } else {
            // In table mode, start editing the clicked cell
            let row = tableView.clickedRow
            let column = tableView.clickedColumn
            guard row >= 0 && column >= 0 else { return }
            guard canEdit else { return }

            // Get the cell view and start editing
            if let cellView = tableView.view(atColumn: column, row: row, makeIfNecessary: false) as? EditableCellView {
                cellView.startEditingFromTable()
            }
        }
    }

    @objc private func previousPage() {
        guard currentOffset > 0 else { return }
        currentOffset = max(0, currentOffset - pageSize)
        if let table = currentTable {
            loadTableData(tableInfo: table)
        }
    }

    @objc private func nextPage() {
        currentOffset += pageSize
        if let table = currentTable {
            loadTableData(tableInfo: table)
        }
    }

    @objc private func addRow() {
        guard currentTable != nil else { return }

        // Add an empty row to local data (not to database yet)
        var columns: [String] = []
        var emptyRow: [Any?] = []

        if let result = queryResult {
            columns = result.columns
            emptyRow = Array(repeating: nil, count: columns.count)
        } else {
            // No data loaded yet, create columns from table info
            if let tableInfo = currentTable {
                columns = tableInfo.columns.map { $0.name }
                emptyRow = Array(repeating: nil, count: columns.count)
            }
        }

        // Add rowid placeholder if needed
        if primaryKeyColumns.isEmpty && !columns.contains("rowid") {
            columns.insert("rowid", at: 0)
            emptyRow.insert(nil, at: 0)
        }

        // Create new result with added row
        var existingRows = queryResult?.rows ?? []
        existingRows.append(emptyRow)

        // Add placeholder identifier for the new row
        rowIdentifiers.append(["rowid": "new"])

        queryResult = QueryResult(columns: columns, rows: existingRows, error: nil)

        // Track the pending new row index
        pendingNewRowIndex = existingRows.count - 1

        // Refresh table and start editing
        tableView.reloadData()

        // Scroll to and select the new row
        DispatchQueue.main.async { [weak self] in
            guard let self = self, let rowIndex = self.pendingNewRowIndex else { return }
            self.tableView.selectRowIndexes(IndexSet(integer: rowIndex), byExtendingSelection: false)
            self.tableView.scrollRowToVisible(rowIndex)

            // Start editing first editable column
            let startCol = self.primaryKeyColumns.isEmpty ? 1 : 0
            if startCol < self.tableView.numberOfColumns {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
                    guard let self = self else { return }
                    if let cellView = self.tableView.view(atColumn: startCol, row: rowIndex, makeIfNecessary: true) as? EditableCellView {
                        cellView.isNewRow = true
                        cellView.onCancelNewRow = { [weak self] in
                            self?.cancelNewRow()
                        }
                        cellView.onLocalUpdate = { [weak self] newValue in
                            self?.updateLocalData(row: rowIndex, column: startCol, newValue: newValue)
                        }
                        cellView.onCommitNewRow = { [weak self] in
                            self?.commitNewRow()
                        }
                        cellView.startEditingFromTable()
                    }
                }
            }
        }
    }

    private func updateLocalData(row: Int, column: Int, newValue: Any?) {
        guard let result = queryResult, row < result.rows.count, column < result.columns.count else { return }

        // Create a new rows array with the updated value
        var updatedRows = result.rows
        updatedRows[row][column] = newValue
        queryResult = QueryResult(columns: result.columns, rows: updatedRows, error: nil)
    }

    private func commitNewRow() {
        guard let rowIndex = pendingNewRowIndex,
              let result = queryResult,
              rowIndex < result.rows.count else {
            pendingNewRowIndex = nil
            return
        }

        // Show confirmation dialog
        let alert = NSAlert()
        alert.messageText = L("edit.confirm.title")
        alert.informativeText = L("edit.confirm.message")
        alert.alertStyle = .warning
        alert.addButton(withTitle: L("edit.confirm.save"))
        alert.addButton(withTitle: L("edit.confirm.cancel"))

        if let window = view.window {
            alert.beginSheetModal(for: window) { [weak self] response in
                if response == .alertFirstButtonReturn {
                    self?.insertNewRowToDatabase()
                } else {
                    // User cancelled - keep the pending row in UI for further editing
                }
            }
        }
    }

    private func insertNewRowToDatabase() {
        guard let connection = currentConnection,
              let tableInfo = currentTable,
              let result = queryResult,
              let rowIndex = pendingNewRowIndex,
              rowIndex < result.rows.count else {
            pendingNewRowIndex = nil
            return
        }

        // Build INSERT statement using the current row data
        let currentRow = result.rows[rowIndex]
        var insertColumns: [String] = []
        var insertValues: [String] = []

        // Start from appropriate column index (skip rowid if present)
        let startIdx = primaryKeyColumns.isEmpty ? 1 : 0

        for i in startIdx..<result.columns.count {
            let colName = result.columns[i]
            let colInfo = tableInfo.columns.first { $0.name == colName }

            // Skip primary key columns (auto-generated)
            if primaryKeyColumns.contains(colName) {
                continue
            }

            insertColumns.append(colName)

            let cellValue = currentRow[i]

            // Build value string
            if let value = cellValue {
                if let strValue = value as? String {
                    let escaped = strValue.replacingOccurrences(of: "'", with: "''")
                    insertValues.append("'\(escaped)'")
                } else {
                    insertValues.append("\(value)")
                }
            } else {
                // Check if column has NOT NULL constraint
                if let info = colInfo, !info.isNullable {
                    // Provide default based on type
                    let colType = info.type.lowercased()
                    switch colType {
                    case "integer", "int", "bigint", "smallint", "tinyint":
                        insertValues.append("0")
                    case "real", "double", "float", "decimal", "numeric":
                        insertValues.append("0.0")
                    case "boolean", "bool":
                        insertValues.append("0")
                    default:
                        insertValues.append("''")
                    }
                } else {
                    insertValues.append("NULL")
                }
            }
        }

        let columnsStr = insertColumns.isEmpty ? "" : "(\(insertColumns.joined(separator: ", ")))"
        let valuesStr = insertValues.isEmpty ? "DEFAULT VALUES" : "VALUES (\(insertValues.joined(separator: ", ")))"
        let insertSQL = "INSERT INTO \(tableInfo.name) \(columnsStr) \(valuesStr)"

        do {
            try connection.executeUpdate(insertSQL)

            // Get the last inserted rowid for locating the row after refresh
            let rowidResult = try connection.executeQuery("SELECT last_insert_rowid()")
            let insertedRowid = rowidResult.rows.first?.first

            pendingNewRowIndex = nil
            refresh()

            // Locate and scroll to the newly inserted row
            if let rowid = insertedRowid {
                locateRow(rowid: rowid as Any)
            }
        } catch {
            showError(message: error.localizedDescription)
        }
    }

    private func locateRow(rowid: Any) {
        guard !isLocatingRow else { return }
        isLocatingRow = true

        // First try to find in current page
        for (index, identifier) in rowIdentifiers.enumerated() {
            if let id = identifier["rowid"] {
                if String(describing: id) == String(describing: rowid) {
                    // Found the row - select and scroll to it
                    DispatchQueue.main.async { [weak self] in
                        guard let self = self else { return }
                        self.tableView.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
                        self.tableView.scrollRowToVisible(index)
                        self.isLocatingRow = false
                    }
                    return
                }
            }
        }

        // Not in current page - need to find the correct page
        locateRowInOtherPage(rowid: rowid)
    }

    private func locateRowInOtherPage(rowid: Any) {
        guard let _ = currentConnection,
              let tableInfo = currentTable,
              let total = totalRowCount else {
            isLocatingRow = false
            return
        }

        // For new rows, they are typically at the end (rowid is auto-increment)
        // Calculate the last page
        let lastPage = max(0, (total - 1) / pageSize)
        currentOffset = lastPage * pageSize

        // Load that page
        if let connection = DatabaseManager.shared.connections.first(where: { $0.isConnected() }) {
            currentConnection = connection

            var sql: String
            let orderClause: String
            if let sortCol = sortColumn {
                orderClause = " ORDER BY \(sortCol) \(sortAscending ? "ASC" : "DESC")"
            } else {
                orderClause = ""
            }

            if primaryKeyColumns.isEmpty {
                sql = "SELECT rowid, * FROM \(tableInfo.name)\(orderClause) LIMIT \(pageSize) OFFSET \(currentOffset)"
            } else {
                sql = "SELECT * FROM \(tableInfo.name)\(orderClause) LIMIT \(pageSize) OFFSET \(currentOffset)"
            }

            if let queryRes = try? connection.executeQuery(sql) {
                queryResult = queryRes
                extractRowIdentifiers(result: queryRes)
            }
        }

        // Update UI on main thread
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.tableView.reloadData()
            self.updatePageInfo()

            // Now locate the row in the loaded data
            for (index, identifier) in self.rowIdentifiers.enumerated() {
                if let id = identifier["rowid"] {
                    if String(describing: id) == String(describing: rowid) {
                        self.tableView.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
                        self.tableView.scrollRowToVisible(index)
                        break
                    }
                }
            }
            self.isLocatingRow = false
        }
    }

    private func cancelNewRow() {
        guard let rowIndex = pendingNewRowIndex else { return }

        // Remove the pending row from local data
        if var rows = queryResult?.rows, rowIndex < rows.count {
            rows.remove(at: rowIndex)
            queryResult = QueryResult(columns: queryResult?.columns ?? [], rows: rows, error: nil)
        }

        if rowIndex < rowIdentifiers.count {
            rowIdentifiers.remove(at: rowIndex)
        }

        pendingNewRowIndex = nil
        tableView.reloadData()
    }

    @objc private func deleteRow() {
        guard currentConnection != nil,
              currentTable != nil else { return }

        let selectedRows = tableView.selectedRowIndexes
        if selectedRows.isEmpty {
            return
        }

        // Show confirmation dialog
        let alert = NSAlert()
        alert.messageText = "Delete \(selectedRows.count) row(s)?"
        alert.informativeText = "This action cannot be undone."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Delete")
        alert.addButton(withTitle: "Cancel")

        alert.beginSheetModal(for: view.window!) { response in
            if response == .alertFirstButtonReturn {
                self.performDelete(rows: selectedRows)
            }
        }
    }

    private func performDelete(rows: IndexSet) {
        guard let connection = currentConnection,
              let tableInfo = currentTable else { return }

        for row in rows {
            guard row < rowIdentifiers.count else { continue }

            var whereClause = ""
            if primaryKeyColumns.isEmpty {
                if let rowid = rowIdentifiers[row]["rowid"] {
                    whereClause = "rowid = \(rowid)"
                }
            } else {
                var conditions: [String] = []
                for (col, val) in rowIdentifiers[row] {
                    if let strVal = val as? String {
                        let escaped = strVal.replacingOccurrences(of: "'", with: "''")
                        conditions.append("\(col) = '\(escaped)'")
                    } else {
                        conditions.append("\(col) = \(val)")
                    }
                }
                whereClause = conditions.joined(separator: " AND ")
            }

            let sql = "DELETE FROM \(tableInfo.name) WHERE \(whereClause)"

            do {
                try connection.executeUpdate(sql)
            } catch {
                showError(message: error.localizedDescription)
                return
            }
        }

        refresh()
    }

    // MARK: - Context Menu Actions

    @objc private func contextDeleteRow() {
        let row = tableView.clickedRow
        guard row >= 0 else { return }

        // Select the clicked row
        tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)

        // Use existing delete logic
        deleteRow()
    }

    @objc private func contextDeleteSelectedRows() {
        // Use existing delete logic for multiple selected rows
        deleteRow()
    }

    @objc private func contextEditCell() {
        let row = tableView.clickedRow
        let column = tableView.clickedColumn
        guard row >= 0 && column >= 0 else { return }
        guard canEdit else { return }

        // Select the clicked row
        tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)

        // Start editing the clicked cell
        if let cellView = tableView.view(atColumn: column, row: row, makeIfNecessary: false) as? EditableCellView {
            cellView.startEditingFromTable()
        }
    }

    @objc private func contextClearCell() {
        let row = tableView.clickedRow
        let column = tableView.clickedColumn
        guard row >= 0 && column >= 0 else { return }
        guard canEdit else { return }

        // Select the clicked row
        tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)

        // Clear the cell and start editing
        if let cellView = tableView.view(atColumn: column, row: row, makeIfNecessary: false) as? EditableCellView {
            cellView.clearAndEdit()
        }
    }

    private func saveEdit(row: Int, column: Int, newValue: Any?) {
        guard let connection = currentConnection,
              let tableInfo = currentTable,
              let result = queryResult,
              column < result.columns.count else { return }

        // Regular update for existing rows only
        guard row < rowIdentifiers.count else { return }

        let columnName = result.columns[column]

        // Build UPDATE statement
        var setClause: String
        if let value = newValue {
            if let strValue = value as? String {
                let escaped = strValue.replacingOccurrences(of: "'", with: "''")
                setClause = "\(columnName) = '\(escaped)'"
            } else {
                setClause = "\(columnName) = \(value)"
            }
        } else {
            setClause = "\(columnName) = NULL"
        }

        var whereClause = ""
        if primaryKeyColumns.isEmpty {
            if let rowid = rowIdentifiers[row]["rowid"] {
                whereClause = "rowid = \(rowid)"
            }
        } else {
            var conditions: [String] = []
            for (col, val) in rowIdentifiers[row] {
                if let strVal = val as? String {
                    let escaped = strVal.replacingOccurrences(of: "'", with: "''")
                    conditions.append("\(col) = '\(escaped)'")
                } else {
                    conditions.append("\(col) = \(val)")
                }
            }
            whereClause = conditions.joined(separator: " AND ")
        }

        let sql = "UPDATE \(tableInfo.name) SET \(setClause) WHERE \(whereClause)"

        do {
            try connection.executeUpdate(sql)
            // Update local data
            var updatedRows = result.rows
            updatedRows[row][column] = newValue
            queryResult = QueryResult(columns: result.columns, rows: updatedRows, error: nil)
        } catch {
            showError(message: error.localizedDescription)
        }
    }

    private func showError(message: String) {
        if let window = view.window {
            let alert = NSAlert()
            alert.messageText = "Error"
            alert.informativeText = message
            alert.alertStyle = .warning
            alert.beginSheetModal(for: window)
        }
    }
}

extension ContentViewController: NSTableViewDataSource {
    func numberOfRows(in tableView: NSTableView) -> Int {
        if isOverviewMode {
            return overviewTables.count
        }
        return queryResult?.rows.count ?? 0
    }
}

extension ContentViewController: NSTableViewDelegate {
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        if isOverviewMode {
            return overviewCell(tableView: tableView, tableColumn: tableColumn, row: row)
        }

        guard let result = queryResult, row < result.rows.count else { return nil }

        let columnIndex = Int(tableColumn?.identifier.rawValue.dropFirst(4) ?? "0") ?? 0
        guard columnIndex < result.columns.count else { return nil }

        let value = result.rows[row][columnIndex]
        let identifier = NSUserInterfaceItemIdentifier("DataCell")

        var cell = tableView.makeView(withIdentifier: identifier, owner: nil) as? EditableCellView
        if cell == nil {
            cell = EditableCellView()
            cell?.identifier = identifier
        }

        cell?.configure(value: value, isEditable: canEdit)

        // Check if this is the pending new row
        let isPendingNewRow = (row == pendingNewRowIndex)

        if isPendingNewRow {
            cell?.isNewRow = true
            cell?.onCancelNewRow = { [weak self] in
                self?.cancelNewRow()
            }
            cell?.onLocalUpdate = { [weak self] newValue in
                self?.updateLocalData(row: row, column: columnIndex, newValue: newValue)
            }
            cell?.onCommitNewRow = { [weak self] in
                self?.commitNewRow()
            }
            cell?.onTab = { [weak self] forward in
                self?.moveToNextCell(row: row, column: columnIndex, forward: forward)
            }
            cell?.onEdit = nil  // Don't use normal save for new row
        } else {
            cell?.isNewRow = false
            cell?.onCancelNewRow = nil
            cell?.onLocalUpdate = nil
            cell?.onCommitNewRow = nil
            cell?.onTab = { [weak self] forward in
                self?.moveToNextCell(row: row, column: columnIndex, forward: forward)
            }
            cell?.onEdit = { [weak self] newValue in
                self?.saveEdit(row: row, column: columnIndex, newValue: newValue)
            }
        }

        return cell
    }

    private func moveToNextCell(row: Int, column: Int, forward: Bool) {
        let totalColumns = tableView.numberOfColumns
        let totalRows = tableView.numberOfRows

        // Skip rowid column if present
        let startCol = primaryKeyColumns.isEmpty ? 1 : 0

        var nextCol = column
        var nextRow = row

        if forward {
            nextCol += 1
            if nextCol >= totalColumns {
                nextCol = startCol
                nextRow += 1
            }
        } else {
            nextCol -= 1
            if nextCol < startCol {
                nextCol = totalColumns - 1
                nextRow -= 1
            }
        }

        // Check bounds
        guard nextRow >= 0 && nextRow < totalRows && nextCol >= startCol && nextCol < totalColumns else { return }

        // Select the new row
        tableView.selectRowIndexes(IndexSet(integer: nextRow), byExtendingSelection: false)

        // Start editing the next cell
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            if let cellView = self.tableView.view(atColumn: nextCol, row: nextRow, makeIfNecessary: true) as? EditableCellView {
                cellView.startEditingFromTable()
            }
        }
    }

    private func overviewCell(tableView: NSTableView, tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard row < overviewTables.count else { return nil }
        let tableInfo = overviewTables[row]

        let identifier = NSUserInterfaceItemIdentifier("OverviewCell")
        var cell = tableView.makeView(withIdentifier: identifier, owner: nil) as? NSTableCellView
        if cell == nil {
            cell = NSTableCellView()
            cell?.identifier = identifier
            let textField = NSTextField()
            textField.isBezeled = false
            textField.drawsBackground = false
            textField.isEditable = false
            cell?.textField = textField
            cell?.addSubview(textField)
            textField.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                textField.leadingAnchor.constraint(equalTo: cell!.leadingAnchor),
                textField.trailingAnchor.constraint(equalTo: cell!.trailingAnchor),
                textField.centerYAnchor.constraint(equalTo: cell!.centerYAnchor)
            ])
        }

        let columnId = tableColumn?.identifier.rawValue ?? ""
        switch columnId {
        case "name":
            cell?.textField?.stringValue = tableInfo.name
        case "type":
            cell?.textField?.stringValue = tableInfo.type == .view ? "View" : "Table"
        case "rows":
            cell?.textField?.stringValue = "-" // Row count would need extra query
        default:
            cell?.textField?.stringValue = ""
        }

        return cell
    }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        return 24
    }

    func tableView(_ tableView: NSTableView, didClick tableColumn: NSTableColumn) {
        guard let result = queryResult else { return }

        let columnIndex = Int(tableColumn.identifier.rawValue.dropFirst(4)) ?? 0
        guard columnIndex < result.columns.count else { return }

        let columnName = result.columns[columnIndex]

        if sortColumn == columnName {
            sortAscending.toggle()
        } else {
            sortColumn = columnName
            sortAscending = true
        }

        // Update sort indicators
        for column in tableView.tableColumns {
            tableView.setIndicatorImage(nil, in: column)
        }

        let sortImage: NSImage?
        if sortAscending {
            sortImage = NSImage(systemSymbolName: "chevron.up", accessibilityDescription: "Ascending")
        } else {
            sortImage = NSImage(systemSymbolName: "chevron.down", accessibilityDescription: "Descending")
        }
        tableView.setIndicatorImage(sortImage, in: tableColumn)

        currentOffset = 0
        if let table = currentTable {
            loadTableData(tableInfo: table)
        }
    }

    func copySelectedCells() {
        guard let result = queryResult else { return }

        let selectedRows = tableView.selectedRowIndexes
        let selectedColumns = tableView.selectedColumnIndexes

        if selectedRows.isEmpty || selectedColumns.isEmpty {
            return
        }

        var copiedText = ""
        let sortedRows = selectedRows.sorted()
        let sortedColumns = selectedColumns.sorted()

        for (rowIndex, row) in sortedRows.enumerated() {
            guard row < result.rows.count else { continue }
            for (colIndex, col) in sortedColumns.enumerated() {
                guard col < result.rows[row].count else { continue }
                let value = result.rows[row][col]
                if let v = value {
                    copiedText += String(describing: v)
                }
                if colIndex < sortedColumns.count - 1 {
                    copiedText += "\t"
                }
            }
            if rowIndex < sortedRows.count - 1 {
                copiedText += "\n"
            }
        }

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(copiedText, forType: .string)
    }
}

extension ContentViewController: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        // Clear existing items
        menu.removeAllItems()

        let selectedRows = tableView.selectedRowIndexes
        let clickedRow = tableView.clickedRow
        let clickedColumn = tableView.clickedColumn

        // If multiple rows are selected and clicked row is in selection
        if selectedRows.count > 1 && selectedRows.contains(clickedRow) {
            // Multi-row selection mode: only show delete
            menu.addItem(NSMenuItem(title: L("table.context.deleteSelected"), action: #selector(contextDeleteSelectedRows), keyEquivalent: ""))
        } else if clickedRow >= 0 && clickedColumn >= 0 && canEdit {
            // Single cell mode: show all options
            menu.addItem(NSMenuItem(title: L("table.context.addRow"), action: #selector(addRow), keyEquivalent: ""))
            menu.addItem(NSMenuItem.separator())
            menu.addItem(NSMenuItem(title: L("table.context.delete"), action: #selector(contextDeleteRow), keyEquivalent: ""))
            menu.addItem(NSMenuItem.separator())
            menu.addItem(NSMenuItem(title: L("table.context.editCell"), action: #selector(contextEditCell), keyEquivalent: ""))
            menu.addItem(NSMenuItem(title: L("table.context.clearCell"), action: #selector(contextClearCell), keyEquivalent: ""))
        } else if canEdit {
            // Empty area or non-editable area: show add row option
            menu.addItem(NSMenuItem(title: L("table.context.addRow"), action: #selector(addRow), keyEquivalent: ""))
        }
    }
}

class EditableCellView: NSTableCellView, NSTextFieldDelegate {
    private var valueLabel: NSTextField!
    private var editField: NSTextField!
    var onEdit: ((Any?) -> Void)?
    var onCancelNewRow: (() -> Void)?
    var onLocalUpdate: ((Any?) -> Void)?  // For new row: update local data only
    var onCommitNewRow: (() -> Void)?     // For new row: commit to database
    var onTab: ((Bool) -> Void)?          // Tab navigation: true = forward, false = backward
    var isNewRow = false
    private var originalValue: String = ""
    private var isEditing = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)

        valueLabel = NSTextField()
        valueLabel.isBezeled = false
        valueLabel.drawsBackground = false
        valueLabel.isEditable = false
        valueLabel.isSelectable = true
        valueLabel.lineBreakMode = .byTruncatingTail
        valueLabel.maximumNumberOfLines = 1
        valueLabel.cell?.wraps = false
        valueLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(valueLabel)

        editField = NSTextField()
        editField.isBezeled = true
        editField.bezelStyle = .roundedBezel
        editField.isHidden = true
        editField.translatesAutoresizingMaskIntoConstraints = false
        editField.delegate = self
        addSubview(editField)

        NSLayoutConstraint.activate([
            valueLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            valueLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            valueLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            editField.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            editField.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2),
            editField.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(value: Any?, isEditable: Bool) {
        if let value = value {
            var displayString = String(describing: value)
            // Only show first line for multi-line content
            let lines = displayString.components(separatedBy: .newlines)
            if lines.count > 1 {
                displayString = lines[0] + "..."
            }
            valueLabel.stringValue = displayString
            valueLabel.textColor = .labelColor
            editField.stringValue = String(describing: value)
        } else {
            valueLabel.stringValue = "NULL"
            valueLabel.textColor = .systemGray
            editField.stringValue = ""
        }

        if isEditable {
            valueLabel.allowsEditingTextAttributes = true
        }
    }

    override func mouseDown(with event: NSEvent) {
        if editField.isHidden && event.clickCount == 2 {
            startEditing()
        } else {
            super.mouseDown(with: event)
        }
    }

    private func startEditing() {
        isEditing = true
        originalValue = editField.stringValue
        valueLabel.isHidden = true
        editField.isHidden = false
        window?.makeFirstResponder(editField)
    }

    func startEditingFromTable() {
        startEditing()
    }

    func clearAndEdit() {
        editField.stringValue = ""
        startEditing()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            // Escape - cancel editing
            cancelEditing()
            return true
        }
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            // Return key - for new row, commit the row
            if isNewRow {
                // First apply any pending local update
                if isEditing && editField.stringValue != originalValue {
                    applyLocalUpdate()
                }
                finishEditing(cancelled: false)
                onCommitNewRow?()
                return true
            }
        }
        if commandSelector == #selector(NSResponder.insertTab(_:)) {
            // Tab key - move to next cell
            if isEditing && editField.stringValue != originalValue {
                if isNewRow {
                    applyLocalUpdate()
                } else {
                    applyEdit()
                }
            } else {
                finishEditing(cancelled: false)
            }
            onTab?(true)  // true = forward
            return true
        }
        if commandSelector == #selector(NSResponder.insertBacktab(_:)) {
            // Shift+Tab - move to previous cell
            if isEditing && editField.stringValue != originalValue {
                if isNewRow {
                    applyLocalUpdate()
                } else {
                    applyEdit()
                }
            } else {
                finishEditing(cancelled: false)
            }
            onTab?(false)  // false = backward
            return true
        }
        return false
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        guard isEditing else { return }
        isEditing = false

        // Check if value changed
        let newString = editField.stringValue
        if newString != originalValue {
            // Value changed
            if isNewRow {
                // For new row: just update local data, don't save to DB yet
                applyLocalUpdate()
            } else {
                // For existing row: confirm edit
                confirmEdit()
            }
        } else {
            // No change - just restore display
            finishEditing(cancelled: true)
        }
    }

    private func confirmEdit() {
        let skipConfirm = UserDefaults.standard.bool(forKey: "settings.skipEditConfirm")

        if skipConfirm {
            applyEdit()
        } else {
            let alert = NSAlert()
            alert.messageText = L("edit.confirm.title")
            alert.informativeText = L("edit.confirm.message")
            alert.alertStyle = .warning
            alert.addButton(withTitle: L("edit.confirm.save"))
            alert.addButton(withTitle: L("edit.confirm.cancel"))

            let checkbox = NSButton(checkboxWithTitle: L("edit.confirm.dontAsk"), target: nil, action: nil)
            alert.accessoryView = checkbox

            if let window = window {
                alert.beginSheetModal(for: window) { [weak self] response in
                    if response == .alertFirstButtonReturn {
                        // Save
                        if checkbox.state == .on {
                            UserDefaults.standard.set(true, forKey: "settings.skipEditConfirm")
                        }
                        self?.applyEdit()
                    } else {
                        // Cancel
                        self?.finishEditing(cancelled: true)
                    }
                }
            }
        }
    }

    private func applyLocalUpdate() {
        let newString = editField.stringValue
        if newString.isEmpty {
            onLocalUpdate?(nil)
            valueLabel.stringValue = "NULL"
            valueLabel.textColor = .systemGray
        } else {
            onLocalUpdate?(newString)
            var displayString = newString
            let lines = displayString.components(separatedBy: .newlines)
            if lines.count > 1 {
                displayString = lines[0] + "..."
            }
            valueLabel.stringValue = displayString
            valueLabel.textColor = .labelColor
        }
        finishEditing(cancelled: false)
    }

    private func applyEdit() {
        let newString = editField.stringValue
        if newString.isEmpty {
            onEdit?(nil)
            valueLabel.stringValue = "NULL"
            valueLabel.textColor = .systemGray
        } else {
            onEdit?(newString)
            var displayString = newString
            let lines = displayString.components(separatedBy: .newlines)
            if lines.count > 1 {
                displayString = lines[0] + "..."
            }
            valueLabel.stringValue = displayString
            valueLabel.textColor = .labelColor
        }
        finishEditing(cancelled: false)
    }

    private func cancelEditing() {
        if isNewRow {
            isNewRow = false
            onCancelNewRow?()
        }
        editField.stringValue = originalValue
        finishEditing(cancelled: true)
    }

    private func finishEditing(cancelled: Bool) {
        isEditing = false
        valueLabel.isHidden = false
        editField.isHidden = true
    }
}
