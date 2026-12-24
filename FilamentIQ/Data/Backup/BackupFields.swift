import Foundation

// What a backup contains, one list per kind of record. BackupTests compares these lists
// with the database structure, so a property added later cannot be forgotten here.

extension Project: BackupRecord {
    static func blank() -> Project { Project(name: "") }

    static var backupFields: [BackupField<Project>] {
        [
            .value("id", \.id),
            .value("name", \.name),
            .value("details", \.details),
            .value("statusRaw", \.statusRaw),
            .value("dueDate", \.dueDate),
            .value("completedAt", \.completedAt),
            .value("notes", \.notes),
            .value("isDemo", \.isDemo),
            .value("createdAt", \.createdAt),
            .value("updatedAt", \.updatedAt),
            .link("customer", \.customer),
            .link("acceptedQuote", \.acceptedQuote)
        ]
    }
}

extension ProjectPart: BackupRecord {
    static func blank() -> ProjectPart { ProjectPart(name: "") }

    static var backupFields: [BackupField<ProjectPart>] {
        [
            .value("id", \.id),
            .value("name", \.name),
            .value("quantity", \.quantity),
            .value("notes", \.notes),
            .value("sortOrder", \.sortOrder),
            .link("project", \.project)
        ]
    }
}

extension PrintJob: BackupRecord {
    static func blank() -> PrintJob { PrintJob(name: "", currencyCode: "") }

    static var backupFields: [BackupField<PrintJob>] {
        [
            .value("id", \.id),
            .value("name", \.name),
            .value("statusRaw", \.statusRaw),
            .value("plannedQuantity", \.plannedQuantity),
            .value("estimatedHoursMicros", \.estimatedHoursMicros),
            .value("estimatedCostMinor", \.estimatedCostMinor),
            .value("currencyCode", \.currencyCode),
            .value("notes", \.notes),
            .value("sortOrder", \.sortOrder),
            .value("createdAt", \.createdAt),
            .link("part", \.part),
            .link("printer", \.printer)
        ]
    }
}

extension JobMaterial: BackupRecord {
    static func blank() -> JobMaterial { JobMaterial(plannedMicros: 0) }

    static var backupFields: [BackupField<JobMaterial>] {
        [
            .value("id", \.id),
            .value("plannedMicros", \.plannedMicros),
            .value("sortOrder", \.sortOrder),
            .link("job", \.job),
            .link("material", \.material)
        ]
    }
}

extension PrintRun: BackupRecord {
    static func blank() -> PrintRun { PrintRun(outcome: .succeeded, currencyCode: "") }

    static var backupFields: [BackupField<PrintRun>] {
        [
            .value("id", \.id),
            .value("finishedAt", \.finishedAt),
            .value("outcomeRaw", \.outcomeRaw),
            .value("isReprint", \.isReprint),
            .value("goodPieces", \.goodPieces),
            .value("actualHoursMicros", \.actualHoursMicros),
            .value("actualCostMinor", \.actualCostMinor),
            .value("currencyCode", \.currencyCode),
            .value("notes", \.notes),
            .link("job", \.job),
            .link("printer", \.printer)
        ]
    }
}

extension Printer: BackupRecord {
    static func blank() -> Printer { Printer(name: "", technology: .fdm) }

    static var backupFields: [BackupField<Printer>] {
        [
            .value("id", \.id),
            .value("name", \.name),
            .value("manufacturer", \.manufacturer),
            .value("modelName", \.modelName),
            .value("technologyRaw", \.technologyRaw),
            .value("purchasePriceMinor", \.purchasePriceMinor),
            .value("currencyCode", \.currencyCode),
            .value("purchaseDate", \.purchaseDate),
            .value("powerWatts", \.powerWatts),
            .value("startingHoursMicros", \.startingHoursMicros),
            .value("hourlyRateMicros", \.hourlyRateMicros),
            .value("rateIncludesMaintenance", \.rateIncludesMaintenance),
            .value("lifespanHours", \.lifespanHours),
            .value("salvageValueMinor", \.salvageValueMinor),
            .value("notes", \.notes),
            .value("photo", \.photo),
            .value("isArchived", \.isArchived),
            .value("isDemo", \.isDemo),
            .value("createdAt", \.createdAt),
            .value("updatedAt", \.updatedAt)
        ]
    }
}

extension PrinterMaintenance: BackupRecord {
    static func blank() -> PrinterMaintenance { PrinterMaintenance(title: "", costMinor: 0, currencyCode: "") }

    static var backupFields: [BackupField<PrinterMaintenance>] {
        [
            .value("id", \.id),
            .value("date", \.date),
            .value("title", \.title),
            .value("notes", \.notes),
            .value("costMinor", \.costMinor),
            .value("currencyCode", \.currencyCode),
            .value("printerHoursMicros", \.printerHoursMicros),
            .value("nextDueDate", \.nextDueDate),
            .value("nextDueHoursMicros", \.nextDueHoursMicros),
            .link("printer", \.printer)
        ]
    }
}

extension MaterialProfile: BackupRecord {
    static func blank() -> MaterialProfile { MaterialProfile(name: "", technology: .fdm, densityMicros: 0) }

    static var backupFields: [BackupField<MaterialProfile>] {
        [
            .value("id", \.id),
            .value("name", \.name),
            .value("technologyRaw", \.technologyRaw),
            .value("densityMicros", \.densityMicros),
            .value("isCustom", \.isCustom),
            .value("createdAt", \.createdAt)
        ]
    }
}

extension Material: BackupRecord {
    static func blank() -> Material { Material(brand: "", typeName: "", colorName: "", technology: .fdm) }

    static var backupFields: [BackupField<Material>] {
        [
            .value("id", \.id),
            .value("brand", \.brand),
            .value("productName", \.productName),
            .value("technologyRaw", \.technologyRaw),
            .value("typeName", \.typeName),
            .value("colorName", \.colorName),
            .value("colorHex", \.colorHex),
            .value("densityMicros", \.densityMicros),
            .value("diameterMicros", \.diameterMicros),
            .value("lowStockThresholdMicros", \.lowStockThresholdMicros),
            .value("notes", \.notes),
            .value("photo", \.photo),
            .value("isArchived", \.isArchived),
            .value("isDemo", \.isDemo),
            .value("createdAt", \.createdAt),
            .value("updatedAt", \.updatedAt),
            .link("profile", \.profile)
        ]
    }
}

extension MaterialPurchase: BackupRecord {
    static func blank() -> MaterialPurchase { MaterialPurchase(priceMinor: 0, currencyCode: "", originalMicros: 0) }

    static var backupFields: [BackupField<MaterialPurchase>] {
        [
            .value("id", \.id),
            .value("purchaseDate", \.purchaseDate),
            .value("supplier", \.supplier),
            .value("storageLocation", \.storageLocation),
            .value("priceMinor", \.priceMinor),
            .value("currencyCode", \.currencyCode),
            .value("originalMicros", \.originalMicros),
            .value("remainingMicros", \.remainingMicros),
            .value("emptyContainerMicros", \.emptyContainerMicros),
            .value("notes", \.notes),
            .value("createdAt", \.createdAt),
            .link("material", \.material)
        ]
    }
}

extension MaterialUsage: BackupRecord {
    static func blank() -> MaterialUsage { MaterialUsage(amountMicros: 0, costMinor: 0, currencyCode: "", reason: .manual) }

    static var backupFields: [BackupField<MaterialUsage>] {
        [
            .value("id", \.id),
            .value("date", \.date),
            .value("amountMicros", \.amountMicros),
            .value("costMinor", \.costMinor),
            .value("currencyCode", \.currencyCode),
            .value("reasonRaw", \.reasonRaw),
            .value("notes", \.notes),
            .link("purchase", \.purchase),
            .link("run", \.run)
        ]
    }
}

extension Customer: BackupRecord {
    static func blank() -> Customer { Customer(name: "") }

    static var backupFields: [BackupField<Customer>] {
        [
            .value("id", \.id),
            .value("name", \.name),
            .value("businessName", \.businessName),
            .value("email", \.email),
            .value("phone", \.phone),
            .value("address", \.address),
            .value("notes", \.notes),
            .value("isArchived", \.isArchived),
            .value("isDemo", \.isDemo),
            .value("createdAt", \.createdAt),
            .value("updatedAt", \.updatedAt)
        ]
    }
}

extension Calculation: BackupRecord {
    static func blank() -> Calculation { Calculation(name: "", technology: .fdm, currencyCode: "") }

    static var backupFields: [BackupField<Calculation>] {
        [
            .value("id", \.id),
            .value("name", \.name),
            .value("technologyRaw", \.technologyRaw),
            .value("quantity", \.quantity),
            .value("currencyCode", \.currencyCode),
            .value("totalCostMinor", \.totalCostMinor),
            .value("totalPriceMinor", \.totalPriceMinor),
            .value("payloadVersion", \.payloadVersion),
            .value("inputPayload", \.inputPayload),
            .value("resultPayload", \.resultPayload),
            .value("isDemo", \.isDemo),
            .value("createdAt", \.createdAt),
            .value("updatedAt", \.updatedAt),
            .link("customer", \.customer)
        ]
    }
}

extension Quote: BackupRecord {
    static func blank() -> Quote { Quote(number: "", currencyCode: "") }

    static var backupFields: [BackupField<Quote>] {
        [
            .value("id", \.id),
            .value("number", \.number),
            .value("title", \.title),
            .value("statusRaw", \.statusRaw),
            .value("issueDate", \.issueDate),
            .value("expirationDate", \.expirationDate),
            .value("currencyCode", \.currencyCode),
            .value("discountMinor", \.discountMinor),
            .value("feesMinor", \.feesMinor),
            .value("feesLabel", \.feesLabel),
            .value("taxName", \.taxName),
            .value("taxRateMicros", \.taxRateMicros),
            .value("terms", \.terms),
            .value("notes", \.notes),
            .value("isDemo", \.isDemo),
            .value("createdAt", \.createdAt),
            .value("updatedAt", \.updatedAt),
            .link("customer", \.customer),
            .link("project", \.project)
        ]
    }
}

extension QuoteLineItem: BackupRecord {
    static func blank() -> QuoteLineItem { QuoteLineItem(title: "", quantity: 1, unitPriceMinor: 0) }

    static var backupFields: [BackupField<QuoteLineItem>] {
        [
            .value("id", \.id),
            .value("title", \.title),
            .value("details", \.details),
            .value("quantity", \.quantity),
            .value("unitPriceMinor", \.unitPriceMinor),
            .value("discountMinor", \.discountMinor),
            .value("sortOrder", \.sortOrder),
            .link("quote", \.quote),
            .link("calculation", \.calculation)
        ]
    }
}

extension RevenueRecord: BackupRecord {
    static func blank() -> RevenueRecord { RevenueRecord(amountBeforeTaxMinor: 0, taxMinor: 0, currencyCode: "") }

    static var backupFields: [BackupField<RevenueRecord>] {
        [
            .value("id", \.id),
            .value("receivedAt", \.receivedAt),
            .value("amountBeforeTaxMinor", \.amountBeforeTaxMinor),
            .value("taxMinor", \.taxMinor),
            .value("currencyCode", \.currencyCode),
            .value("notes", \.notes),
            .value("isDemo", \.isDemo),
            .link("project", \.project),
            .link("quote", \.quote),
            .link("customer", \.customer)
        ]
    }
}

extension Expense: BackupRecord {
    static func blank() -> Expense { Expense(title: "", amountMinor: 0, currencyCode: "", category: .other) }

    static var backupFields: [BackupField<Expense>] {
        [
            .value("id", \.id),
            .value("date", \.date),
            .value("title", \.title),
            .value("amountMinor", \.amountMinor),
            .value("currencyCode", \.currencyCode),
            .value("categoryRaw", \.categoryRaw),
            .value("isCoveredByJobCosts", \.isCoveredByJobCosts),
            .value("notes", \.notes),
            .value("isDemo", \.isDemo),
            .link("project", \.project)
        ]
    }
}

extension BusinessSettings: BackupRecord {
    static func blank() -> BusinessSettings { BusinessSettings() }

    static var backupFields: [BackupField<BusinessSettings>] {
        [
            .value("id", \.id),
            .value("businessName", \.businessName),
            .value("email", \.email),
            .value("phone", \.phone),
            .value("address", \.address),
            .value("logo", \.logo),
            .value("currencyCode", \.currencyCode),
            .value("measurementRaw", \.measurementRaw),
            .value("electricityRateMicros", \.electricityRateMicros),
            .value("laborRateMicros", \.laborRateMicros),
            .value("printerRateMicros", \.printerRateMicros),
            .value("markupMicros", \.markupMicros),
            .value("failureAllowanceMicros", \.failureAllowanceMicros),
            .value("taxName", \.taxName),
            .value("taxRateMicros", \.taxRateMicros),
            .value("quoteTerms", \.quoteTerms),
            .value("quoteValidityDays", \.quoteValidityDays),
            .value("nextQuoteNumber", \.nextQuoteNumber),
            .value("notifyLowStock", \.notifyLowStock),
            .value("notifyMaintenance", \.notifyMaintenance),
            .value("notifyQuoteExpiry", \.notifyQuoteExpiry),
            .value("accentRaw", \.accentRaw),
            .value("usesHigherContrast", \.usesHigherContrast),
            .value("createdAt", \.createdAt),
            .value("updatedAt", \.updatedAt)
        ]
    }
}

extension ActivityEvent: BackupRecord {
    static func blank() -> ActivityEvent { ActivityEvent(kind: .recordAdded, message: "") }

    static var backupFields: [BackupField<ActivityEvent>] {
        [
            .value("id", \.id),
            .value("date", \.date),
            .value("kindRaw", \.kindRaw),
            .value("message", \.message),
            .value("relatedID", \.relatedID),
            .value("isDemo", \.isDemo)
        ]
    }
}
