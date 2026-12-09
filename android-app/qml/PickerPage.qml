pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// Wybór jednej wartości: ze słownika backendu (slug) albo ze stałej listy (staticItems).
// Lista przez ListView — NIE Flickable/ScrollView (landmine 1: tęcza na Fusion + Android 16).
Page {
    id: page
    bottomPadding: SafeArea.margins.bottom  // pasek gestów (patrz ExhibitListPage)

    // slug słownika: types / vendors / statuses / storage-places; pusty = staticItems
    property string slug: ""
    // [{id, name}] — używane, gdy slug pusty (np. sortowanie)
    property var staticItems: []
    property string selectedId: ""
    // Etykieta pozycji „bez filtra”; pusta = brak takiej pozycji (np. sortowanie)
    property string anyLabel: "— dowolny —"

    property var allItems: []
    property bool loading: false
    property string errorMsg: ""
    property string currentDictRid: ""

    signal picked(string id, string name)

    Connections {
        target: apiClient
        enabled: page.StackView.status === StackView.Active
        function onDictionaryResult(requestId, items) {
            if (requestId !== page.currentDictRid) return
            page.loading = false
            page.allItems = items
            page.rebuild()
        }
        function onDictionaryError(requestId, msg) {
            if (requestId !== page.currentDictRid) return
            page.loading = false
            page.errorMsg = msg
        }
    }

    function load() {
        page.errorMsg = ""
        if (page.slug === "") {
            page.allItems = page.staticItems
            page.rebuild()
            return
        }
        page.loading = true
        page.currentDictRid = apiClient.fetchDictionary(page.slug)
    }

    function rebuild() {
        const needle = filterInput.displayText.trim().toLowerCase()
        itemsModel.clear()
        if (page.anyLabel !== "" && needle === "")
            itemsModel.append({ itemId: "", itemName: page.anyLabel })
        for (let i = 0; i < page.allItems.length; ++i) {
            const it = page.allItems[i]
            if (needle === "" || String(it.name).toLowerCase().indexOf(needle) !== -1)
                itemsModel.append({ itemId: String(it.id), itemName: String(it.name) })
        }
    }

    // Ładowanie dopiero po aktywacji: w onCompleted strona ma status Activating, a Connections
    // wyżej słucha tylko Active — szybka odpowiedź (krótki słownik) przepadała w trakcie animacji.
    property bool loadedOnce: false
    StackView.onActivated: {
        if (!page.loadedOnce) {
            page.loadedOnce = true
            page.load()
        }
    }

    ListModel { id: itemsModel }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        // Zawężanie listy (producentów bywa kilkaset)
        Rectangle {
            Layout.fillWidth: true
            Layout.margins: 8
            implicitHeight: 44
            visible: page.allItems.length > 12
            color: "white"
            radius: 6
            border.color: filterInput.activeFocus ? "#00bcd4" : "#888"
            border.width: filterInput.activeFocus ? 2 : 1

            TextInput {
                id: filterInput
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 12
                verticalAlignment: TextInput.AlignVCenter
                font.pixelSize: 16
                color: "black"
                inputMethodHints: Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase
                // displayText zawiera też słowo składane przez klawiaturę (patrz ExhibitListPage)
                onDisplayTextChanged: page.rebuild()
            }
            Label {
                anchors.verticalCenter: parent.verticalCenter
                anchors.left: parent.left
                anchors.leftMargin: 12
                visible: filterInput.displayText === ""
                text: "Zawęź listę…"
                color: "#999"
                font.pixelSize: 16
            }
        }

        Label {
            Layout.fillWidth: true
            Layout.margins: 12
            visible: page.loading || page.errorMsg !== ""
            text: page.loading ? "Ładuję…" : "✗ " + page.errorMsg
            color: page.loading ? "#aaa" : "#ff8080"
            wrapMode: Text.WordWrap
        }

        ListView {
            id: listView
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            model: itemsModel
            reuseItems: true

            delegate: Rectangle {
                id: row
                required property int index
                required property string itemId
                required property string itemName

                width: listView.width
                height: 52
                color: tap.pressed ? "#1a2a3a" : (row.index % 2 === 0 ? "#181818" : "#101010")

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 16
                    anchors.rightMargin: 16
                    Label {
                        text: row.itemName
                        color: row.itemId === "" ? "#aaa" : "white"
                        font.pixelSize: 15
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }
                    Label {
                        text: "✓"
                        visible: row.itemId === page.selectedId
                        color: "#00bcd4"
                        font.pixelSize: 18
                        font.bold: true
                    }
                }

                MouseArea {
                    id: tap
                    anchors.fill: parent
                    onClicked: {
                        page.picked(row.itemId, row.itemId === "" ? "" : row.itemName)
                        stack.pop()
                    }
                }
            }

            Label {
                anchors.centerIn: parent
                visible: itemsModel.count === 0 && !page.loading && page.errorMsg === ""
                text: "Brak pozycji"
                color: "#666"
                font.pixelSize: 16
            }
        }
    }
}
