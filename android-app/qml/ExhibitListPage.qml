pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Page {

    // Edge-to-edge: pasek gestów nachodzi na dół okna (zmierzone: SafeArea.margins.bottom = 24
    // na Androidzie 16). Bez tego przyciski na dole strony leżą pod paskiem nawigacji.
    // Bezpieczne wobec pętli wiązań: padding zmienia geometrię contentItem, a nie samej strony.
    bottomPadding: SafeArea.margins.bottom
    id: page
    title: "Przeglądaj bazę"

    property bool loading: false
    property int currentPage: 0
    property int totalCount: 0
    property bool hasMore: true
    property string errorMsg: ""
    property string currentListRid: ""  // Q-05

    readonly property int pageSize: 50
    // Q-07: cap ListModel — przy 1870 eksponatach * ~30KB base64 thumb = ~55MB
    // bez cap. Cap 500 trzyma ~15MB, prune najstarszych przy append.
    // Trade-off: scroll w gore poza buffer = brak items (ale typowy use case
    // to forward scrolling do znalezienia konkretnego, wiec OK).
    readonly property int maxItems: 500

    // Wyszukiwanie (ZADANIA-wyszukiwanie.md): fraza z pola + stan z FilterPage
    property string searchText: ""
    property var filterState: ({ typeId: "", typeName: "", vendorId: "", vendorName: "",
                                 statusId: "", statusName: "", placeId: "", placeName: "",
                                 hasPhotos: "", sort: "name", order: "asc" })
    // Ustawiane przez FilterPage; przeładowanie dopiero po powrocie na wierzch, bo Connections
    // niżej słucha tylko aktywnej strony — odpowiedź w trakcie animacji by przepadła.
    property bool reloadPending: false
    readonly property int activeFilterCount:
        (filterState.typeId !== "" ? 1 : 0) + (filterState.vendorId !== "" ? 1 : 0)
        + (filterState.statusId !== "" ? 1 : 0) + (filterState.placeId !== "" ? 1 : 0)
        + (filterState.hasPhotos !== "" ? 1 : 0)
    readonly property bool sortChanged: filterState.sort !== "name" || filterState.order !== "asc"
    readonly property bool filtering: searchText.trim() !== "" || activeFilterCount > 0

    ListModel { id: itemsModel }

    Connections {
        target: apiClient
        enabled: page.StackView.status === StackView.Active
        function onExhibitListResult(requestId, info) {
            if (requestId !== page.currentListRid) return  // Q-05
            page.loading = false
            page.errorMsg = ""
            page.totalCount = info.total
            page.currentPage = info.page
            page.hasMore = info.has_more

            const mapped = (info.results || []).map(function (r) {
                return {
                    exhibit_id: r.id,
                    name: r.name || "(bez nazwy)",
                    vendor: r.vendor || "",
                    device_model: r.model || "",
                    thumbnail_b64: r.thumbnail_b64 || ""
                }
            })
            if (mapped.length > 0) {
                itemsModel.append(mapped)
                // Q-07: prune najstarszych przy przekroczeniu cap
                if (itemsModel.count > page.maxItems) {
                    itemsModel.remove(0, itemsModel.count - page.maxItems)
                }
            }
        }
        function onExhibitListError(requestId, msg) {
            if (requestId !== page.currentListRid) return  // Q-05
            page.loading = false
            page.errorMsg = msg
        }
    }

    function queryFilters() {
        const f = page.filterState
        return {
            q: page.searchText,
            type_id: f.typeId, vendor_id: f.vendorId, status_id: f.statusId,
            storage_place_id: f.placeId, has_photos: f.hasPhotos,
            sort: f.sort, order: f.order
        }
    }

    function loadNextPage() {
        if (page.loading || !page.hasMore) return
        page.loading = true
        page.currentListRid = apiClient.listExhibits(page.currentPage + 1, page.pageSize,
                                                     page.queryFilters())  // Q-05
    }

    // Nowe kryteria = lista od zera. Odpowiedź na stare zapytanie odpadnie na filtrze rid.
    function reload() {
        searchDebounce.stop()
        itemsModel.clear()
        page.currentPage = 0
        page.totalCount = 0
        page.hasMore = true
        page.errorMsg = ""
        page.loading = false
        page.currentListRid = ""
        page.loadNextPage()
    }

    function openFilters() {
        // bez tego pole odzyskuje fokus po powrocie i klawiatura zasłania wyniki
        searchInput.focus = false
        Qt.inputMethod.hide()
        const fp = stack.push("FilterPage.qml", page.filterState)
        fp.applied.connect(function (state) {
            page.filterState = state
            page.reloadPending = true
        })
    }

    Timer {
        id: searchDebounce
        interval: 400
        onTriggered: page.reload()
    }

    // Pierwsza strona też dopiero po aktywacji (nie w onCompleted): w trakcie animacji wejścia
    // status = Activating, Connections jest wyłączone i szybka odpowiedź przepadała.
    // Zakrycie listy (Filtry, szczegóły) w trakcie odliczania debounce: nie wysyłaj pod spodem
    // (odpowiedź by przepadła), tylko przeładuj po powrocie.
    StackView.onDeactivating: {
        if (searchDebounce.running) {
            searchDebounce.stop()
            page.reloadPending = true
        }
    }

    StackView.onActivated: {
        if (page.reloadPending) {
            page.reloadPending = false
            page.reload()
        } else if (page.loading) {
            // Zapytanie było w locie, gdy lista była zakryta — odpowiedź mogła przepaść.
            // Ponów tę samą stronę (nowy rid; stara odpowiedź odpadnie na filtrze rid).
            page.loading = false
            page.loadNextPage()
        } else if (page.currentPage === 0) {
            page.loadNextPage()
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        // Pasek wyszukiwania: fraza + przycisk filtrów
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 60
            color: "#1a1a1a"

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 8
                anchors.rightMargin: 8
                spacing: 8

                // Rectangle + TextInput zamiast TextField (landmine 2: mikroskopijny tekst na Fusion)
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 44
                    color: "white"
                    radius: 6
                    border.color: searchInput.activeFocus ? "#00bcd4" : "#888"
                    border.width: searchInput.activeFocus ? 2 : 1

                    TextInput {
                        id: searchInput
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 40
                        verticalAlignment: TextInput.AlignVCenter
                        font.pixelSize: 16
                        color: "black"
                        clip: true
                        inputMethodHints: Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase
                        // displayText, nie text: `text` nie zawiera słowa, które klawiatura
                        // jeszcze składa (Gboard ignoruje ImhNoPredictiveText) — dok. Qt 6.11
                        onDisplayTextChanged: {
                            page.searchText = displayText
                            searchDebounce.restart()
                        }
                        onAccepted: {
                            Qt.inputMethod.hide()
                            page.reload()
                        }
                    }
                    Label {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left
                        anchors.leftMargin: 12
                        visible: searchInput.displayText === ""
                        text: "Szukaj: nazwa, opis, nr seryjny…"
                        color: "#999"
                        font.pixelSize: 15
                    }
                    Label {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.right: parent.right
                        anchors.rightMargin: 12
                        visible: searchInput.displayText !== ""
                        text: "×"   // U+00D7; „✕” nie ma w czcionce Androida (prostokąt)
                        color: "#666"
                        font.pixelSize: 26
                        MouseArea {
                            anchors.fill: parent
                            anchors.margins: -10
                            onClicked: searchInput.clear()  // czyści też tekst składany przez klawiaturę
                        }
                    }
                }

                Rectangle {
                    implicitWidth: 92
                    implicitHeight: 44
                    radius: 6
                    color: filterTap.pressed ? "#0097a7"
                         : (page.activeFilterCount > 0 || page.sortChanged ? "#00bcd4" : "#333")
                    Label {
                        anchors.centerIn: parent
                        text: page.activeFilterCount > 0 ? "Filtry (" + page.activeFilterCount + ")" : "Filtry"
                        color: page.activeFilterCount > 0 || page.sortChanged ? "black" : "white"
                        font.pixelSize: 14
                        font.bold: true
                    }
                    MouseArea { id: filterTap; anchors.fill: parent; onClicked: page.openFilters() }
                }
            }
        }

        // Header bar — licznik + status
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 36
            color: "#1a1a1a"

            RowLayout {
                anchors {
                    fill: parent
                    leftMargin: 12
                    rightMargin: 12
                }
                spacing: 8

                Label {
                    text: page.loading && page.totalCount === 0 ? "Ładuję…"
                        : page.filtering ? "Znaleziono: " + page.totalCount
                        : page.totalCount > 0 ? itemsModel.count + " / " + page.totalCount
                        : "—"
                    color: "white"
                    font.pixelSize: 13
                    font.bold: true
                }
                Item { Layout.fillWidth: true }
                BusyIndicator {
                    running: page.loading
                    visible: running
                    Layout.preferredWidth: 20
                    Layout.preferredHeight: 20
                }
            }
        }

        // Pasek błędu (gdy backend padnie)
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: visible ? 40 : 0
            color: "#3a1a1a"
            visible: page.errorMsg !== ""

            RowLayout {
                anchors.fill: parent
                anchors.margins: 8
                spacing: 8

                Label {
                    text: "✗ " + page.errorMsg
                    color: "#ff8080"
                    font.pixelSize: 12
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                }
                Button {
                    text: "Ponów"
                    onClicked: {
                        page.errorMsg = ""
                        page.loadNextPage()
                    }
                }
            }
        }

        // Lista — ListView ma własny engine scrollowania (nie wrapper Flickable),
        // więc nie wpada w landmine 1 (rainbow ScrollView bug na Fusion+Android 16).
        ListView {
            id: listView
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            spacing: 0
            model: itemsModel
            // Q-08: recycling delegate'ów — bez tego każdy scroll = rebuild Rectangle+RowLayout+Image+...
            reuseItems: true

            // Q-09: onAtYEndChanged zamiast per-pixel onContentYChanged
            // (firs tylko przy zmianie boolean, nie 60-120×/s podczas flicka).
            onAtYEndChanged: {
                if (atYEnd && !page.loading && page.hasMore) {
                    page.loadNextPage()
                }
            }

            delegate: Rectangle {
                id: row
                // Q-01 + Q-13: required properties zamiast implicit context — pozwala
                // na pragma ComponentBehavior: Bound i typed access.
                required property int index
                required property string exhibit_id
                required property string name
                required property string vendor
                required property string device_model
                required property string thumbnail_b64

                width: listView.width
                height: 80
                color: tap.pressed ? "#1a2a3a" : (row.index % 2 === 0 ? "#181818" : "#101010")

                // Q-08 cleanup: gdy delegate trafia do pool, anuluj load żeby zwolnić texture.
                ListView.onPooled: thumbImage.source = ""
                ListView.onReused: {
                    if (row.thumbnail_b64 !== "") {
                        thumbImage.source = "data:image/jpeg;base64," + row.thumbnail_b64
                    }
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 8
                    anchors.rightMargin: 8
                    spacing: 10

                    Rectangle {
                        Layout.preferredWidth: 64
                        Layout.preferredHeight: 64
                        color: "#222"
                        radius: 4

                        Image {
                            id: thumbImage
                            anchors.fill: parent
                            anchors.margins: 1
                            source: row.thumbnail_b64 !== ""
                                ? "data:image/jpeg;base64," + row.thumbnail_b64
                                : ""
                            // Q-06: dekoduj tylko do rozmiaru widocznego (~64dp × 2 retina)
                            // — bez tego cały JPEG idzie do RAM i GPU jako pełna textura.
                            sourceSize.width: 128
                            sourceSize.height: 128
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            cache: false
                            // Q-10: nie krzycz, ale loguj — placeholder Rectangle pod spodem zostanie widoczny.
                            onStatusChanged: if (status === Image.Error) {
                                console.warn("[ExhibitListPage] Image.Error dla", row.exhibit_id)
                            }
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2

                        Label {
                            text: row.name
                            color: "white"
                            font.pixelSize: 14
                            font.bold: true
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }
                        Label {
                            text: {
                                if (row.vendor && row.device_model) return row.vendor + " · " + row.device_model
                                if (row.vendor) return row.vendor
                                if (row.device_model) return row.device_model
                                return "—"
                            }
                            color: "#aaa"
                            font.pixelSize: 12
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }
                    }

                    Label {
                        text: "›"
                        color: "#666"
                        font.pixelSize: 24
                        Layout.rightMargin: 6
                    }
                }

                MouseArea {
                    id: tap
                    anchors.fill: parent
                    onClicked: {
                        stack.push("ExhibitDetailPage.qml", {
                            exhibitId: row.exhibit_id,
                            initialData: {
                                name: row.name,
                                vendor: row.vendor,
                                model: row.device_model,
                                thumbnail_b64: row.thumbnail_b64
                            }
                        })
                    }
                }
            }

            // Pusta lista — komunikat na środku
            Label {
                anchors.centerIn: parent
                visible: itemsModel.count === 0 && !page.loading && page.errorMsg === ""
                text: page.filtering ? "Brak wyników" : "Brak eksponatów"
                color: "#666"
                font.pixelSize: 16
            }
        }
    }
}
