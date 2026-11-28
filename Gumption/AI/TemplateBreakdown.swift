import Foundation

/// Offline breakdown that always works: picks a template by keywords in the task
/// (in any of the app's languages, matched loosely) or falls back to a generic start.
/// Used when Apple Intelligence is off, unsupported or out of free uses.
struct TemplateBreakdown: BreakdownProvider {
    func breakdown(_ title: String, size: BreakdownSize, language: AppLanguage) async throws -> Breakdown {
        Breakdown(steps: Self.steps(for: title, size: size), source: .template)
    }

    enum Kind: CaseIterable {
        case tidy, email, call, laundry, dishes, paperwork, study, shopping, cooking, exercise, generic
    }

    /// Lower-cased keyword stems. Kept short so they match inflected forms (e.g. "убра" → "убрать", "уборка").
    static let keywords: [Kind: [String]] = [
        .tidy: ["clean", "tidy", "declutter", "organiz", "room", "desk", "убра", "убор", "прибра", "aufräum", "putz",
                "ranger", "nettoy", "limpi", "ordenar", "pulire", "riordin", "arrumar", "limpar", "opruim", "städ",
                "rydd", "siivo", "sprząt", "uklid", "uklíd", "temizl", "topla", "片付", "掃除", "청소", "정리", "打扫", "整理", "прибир"],
        .email: ["email", "e-mail", "mail", "inbox", "reply", "message", "письм", "почт", "ответ", "сообщ", "nachricht",
                 "courriel", "correo", "mensaje", "posta", "messaggio", "mensagem", "bericht", "meddel", "besked",
                 "viesti", "wiadomo", "zpráv", "mesaj", "メール", "返信", "메일", "답장", "邮件", "郵件", "回复", "лист"],
        .call: ["call", "phone", "ring", "appointment", "dentist", "doctor", "позвон", "звон", "запис", "врач", "anruf",
                "termin", "appel", "téléphon", "llamar", "cita", "chiamar", "telefon", "ligar", "consulta", "bellen",
                "ringe", "soit", "zadzwo", "zavolat", "ara", "randevu", "電話", "予約", "전화", "예약", "打电话", "預約", "预约", "подзвон"],
        .laundry: ["laundry", "wash clothes", "washing", "стирк", "стира", "постира", "wäsche", "lessive", "colada",
                   "bucato", "roupa", "was ", "tvätt", "vask", "pyykki", "pranie", "prádl", "çamaşır", "洗濯", "빨래", "洗衣", "прання"],
        .dishes: ["dishes", "dishwasher", "посуд", "geschirr", "vaisselle", "platos", "piatti", "louça", "afwas",
                  "disk", "oppvask", "tiskit", "naczyni", "nádobí", "bulaşık", "皿", "설거지", "洗碗", "碗"],
        .paperwork: ["tax", "form", "bill", "invoice", "paperwork", "document", "budget", "налог", "документ", "счет",
                     "счёт", "квитанц", "заявлен", "steuer", "rechnung", "formular", "impôt", "facture", "impuesto",
                     "factura", "tasse", "bolletta", "imposto", "conta", "belasting", "skatt", "vero", "lasku", "podat",
                     "faktur", "daně", "vergi", "fatura", "税", "書類", "請求", "세금", "서류", "税务", "账单", "帳單", "податк", "рахун"],
        .study: ["study", "homework", "essay", "read", "learn", "exam", "write", "report", "учи", "урок", "домашк",
                 "эссе", "читать", "прочит", "экзам", "написать", "отчет", "отчёт", "lernen", "hausaufgab", "étudi",
                 "devoir", "estudi", "tarea", "studi", "compiti", "estudar", "leren", "plugga", "lukea", "opiskel",
                 "uczyć", "nauk", "učit", "ödev", "çalış", "勉強", "宿題", "레포트", "공부", "숙제", "学习", "作业", "學習", "вчи"],
        .shopping: ["shop", "groceries", "buy", "store", "купить", "магазин", "продукт", "einkauf", "kaufen", "courses",
                    "acheter", "compra", "spesa", "comprar", "boodschap", "handla", "handle", "osta", "kaup", "zakup",
                    "nákup", "alışveriş", "買い物", "장보기", "구매", "买", "購物", "купи"],
        .cooking: ["cook", "dinner", "lunch", "meal", "bake", "готов", "ужин", "обед", "kochen", "cuisin", "cocinar",
                   "cucinar", "cozinhar", "koken", "laga mat", "lage mat", "kokata", "gotowa", "vařit", "yemek", "料理",
                   "요리", "做饭", "做飯", "готув"],
        .exercise: ["workout", "exercise", "gym", "run", "yoga", "walk", "трениров", "зарядк", "спорт", "бег", "прогул",
                    "sport", "training", "laufen", "faire du", "ejercicio", "correr", "allenament", "exercício", "sporten",
                    "träna", "trene", "treenata", "ćwicz", "cvič", "egzersiz", "spor", "運動", "운동", "锻炼", "運動", "тренув"],
    ]

    static func kind(for title: String) -> Kind {
        let text = " " + title.lowercased() + " "
        // Earlier kinds win on ties: "clean the dishes" is about dishes, so dishes come before tidy.
        let order: [Kind] = [.dishes, .laundry, .email, .call, .paperwork, .study, .shopping, .cooking, .exercise, .tidy]
        return order.first { kind in keywords[kind, default: []].contains { text.contains($0) } } ?? .generic
    }

    static func steps(for title: String, size: BreakdownSize) -> [PlannedStep] {
        let all = fullSteps(kind(for: title))
        switch size {
        case .smaller: return all
        case .fewer: return [all[0], all[all.count / 2], all[all.count - 1]] + (all.count > 6 ? [all[all.count - 2]] : [])
        }
    }

    // Seven steps each; "fewer" picks a subset. First step is always 1–2 minutes.
    private static func fullSteps(_ kind: Kind) -> [PlannedStep] {
        func s(_ text: String.LocalizationValue, _ minutes: Int) -> PlannedStep {
            PlannedStep(text: String(localized: text), minutes: minutes)
        }
        switch kind {
        case .tidy:
            return [s("Grab a bag or a box", 1), s("Pick up anything that's trash", 3), s("Put dishes in the kitchen", 3),
                    s("Gather clothes into one pile", 3), s("Clear one surface completely", 5),
                    s("Put five things back where they live", 5), s("Look around and enjoy the difference", 1)]
        case .email:
            return [s("Open the message", 1), s("Read it once, no reply yet", 2), s("Write one sentence: the main point", 3),
                    s("Add a greeting and a sign-off", 2), s("Read it back once", 2), s("Press Send", 1),
                    s("Archive it so it's off your mind", 1)]
        case .call:
            return [s("Find the phone number", 2), s("Write down what you want to say in three words", 2),
                    s("Have your calendar or documents open", 2), s("Take a slow breath", 1), s("Dial the number", 1),
                    s("Say your three words", 5), s("Write down what was agreed", 2)]
        case .laundry:
            return [s("Carry the laundry basket to the machine", 2), s("Sort out darks and lights", 3),
                    s("Load the machine", 2), s("Add detergent and press Start", 1), s("Set a timer for when it's done", 1),
                    s("Hang or dry the clothes", 10), s("Fold just the top layer", 5)]
        case .dishes:
            return [s("Turn on some music", 1), s("Clear the sink", 3), s("Fill the sink or open the dishwasher", 2),
                    s("Do only the cups first", 5), s("Then the plates", 5), s("Then everything else", 10),
                    s("Wipe the counter once", 2)]
        case .paperwork:
            return [s("Find the document and put it in front of you", 2), s("Read just the first page", 3),
                    s("Circle what needs your answer", 3), s("Gather the numbers or papers it asks for", 5),
                    s("Fill in the easy fields first", 10), s("Fill in what's left", 10), s("Send it or put it in an envelope", 3)]
        case .study:
            return [s("Open the book or the file", 1), s("Read the title and headings only", 3),
                    s("Pick one small section", 1), s("Work on that section", 10), s("Write one line about what you learned", 2),
                    s("Take a short stretch", 2), s("Pick the next section", 10)]
        case .shopping:
            return [s("Open a notes app", 1), s("Write the three things you need most", 2), s("Check the fridge for the rest", 3),
                    s("Grab your bag and keys", 2), s("Go to the store or open the app", 5), s("Get what's on the list", 15),
                    s("Put things away when you're back", 5)]
        case .cooking:
            return [s("Choose what to make", 2), s("Take out everything you'll need", 3), s("Wash and chop one thing", 5),
                    s("Start the stove or oven", 1), s("Cook the main part", 15), s("Set the table or grab a plate", 2),
                    s("Put dirty dishes in the sink", 2)]
        case .exercise:
            return [s("Put on comfortable clothes", 2), s("Fill a water bottle", 1), s("Stretch for one minute", 1),
                    s("Do the easiest five minutes", 5), s("Keep going for five more if you can", 5),
                    s("Cool down and stretch", 3), s("Drink some water", 1)]
        case .generic:
            return [s("Get what you need for it in front of you", 2), s("Decide what \u{201C}done for now\u{201D} looks like", 2),
                    s("Do the very first small piece", 5), s("Do the next small piece", 5), s("Take a short breather", 2),
                    s("Do one more piece", 10), s("Write down where you stopped", 1)]
        }
    }
}
