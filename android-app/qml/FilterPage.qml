pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// Filtry i sortowanie listy eksponatów. Zwarty formularz BEZ przewijania
// (landmine 1: Flickable/ScrollView = tęcza na Fusion + Android 16).
Page {
    id: page
    title: "Filtry"
    bottomPadding: SafeArea.margins.bottom

    property string typeId: ""
    property string typeName: ""
    property string vendorId: ""
    property string vendorName: ""
    property string statusId: ""
    property string statusName: ""
    property string placeId: ""
    property string placeName: ""
    property string hasPhotos: ""    // "" | "true" | "false"
    property string sort: "name"
    property string order: "asc"

    readonly property var sortOptions: [
        { id: "name", name: "Nazwa" },
        { id: "vendor", name: "Producent" },
        { id: "model", name: "Model" },
        { id: "type", name: "Typ" },
        { id: "year", name: "Rok produkcji" },
        { id: "status", name: "Status" },
        { id: "storage", name: "Miejsce" }
    ]

    // Stan przekazywany liście (nazwy tylko do wyświetlenia przy ponownym otwarciu)
    signal applied(var state)

    function sortName(id) {
        for (let i = 0; i < sortOptions.length; ++i)
            if (sortOptions[i].id === id) return sortOptions[i].name
        return id
    }

    function openPicker(title, slug, selectedId, onPicked) {
        const picker = stack.push("PickerPage.qml", { title: title, slug: slug, selectedId: selectedId })
        picker.picked.connect(onPicked)
    }

    function clearAll() {
        typeId = ""; typeName = ""
        vendorId = ""; vendorName = ""
        statusId = ""; statusName = ""
        placeId = ""; placeName = ""
        hasPhotos = ""; sort = "name"; order = "asc"
    }

    component FilterRow: Rectangle {
        id: fr
        property string label
        property string value
        signal tapped()
        Layout.fillWidth: true
        implicitHeight: 52
        color: frTap.pressed ? "#1a2a3a" : "#181818"
        radius: 6
        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 14
            anchors.rightMargin: 14
            Label { text: fr.label; color: "#ccc"; font.pixelSize: 15; Layout.preferredWidth: 110 }
            Label {
                text: fr.value !== "" ? fr.value : "dowolny"
                color: fr.value !== "" ? "#00bcd4" : "#777"
                font.pixelSize: 15
                font.bold: fr.value !== ""
                elide: Text.ElideRight
                Layout.fillWidth: true
            }
            Label { text: "›"; color: "#666"; font.pixelSize: 22 }
        }
        MouseArea { id: frTap; anchors.fill: parent; onClicked: fr.tapped() }
    }

    // Przełącznik kilku opcji jako rząd przycisków (Rectangle zamiast natywnych kontrolek)
    component Segments: RowLayout {
        id: seg
        property var options: []    // [{id, name}]
        property string current: ""
        signal chosen(string id)
        Layout.fillWidth: true
        spacing: 6
        Repeater {
            model: seg.options
            delegate: Rectangle {
                id: segBtn
                required property var modelData
                Layout.fillWidth: true
                implicitHeight: 40
                radius: 5
                color: segBtn.modelData.id === seg.current ? "#00bcd4" : "#2a2a2a"
                Label {
                    anchors.centerIn: parent
                    text: segBtn.modelData.name
                    color: segBtn.modelData.id === seg.current ? "black" : "#ddd"
                    font.pixelSize: 14
                }
                MouseArea { anchors.fill: parent; onClicked: seg.chosen(segBtn.modelData.id) }
            }
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 12
        spacing: 8

        FilterRow {
            label: "Typ"; value: page.typeName
            onTapped: page.openPicker("Typ", "types", page.typeId,
                function (id, name) { page.typeId = id; page.typeName = name })
        }
        FilterRow {
            label: "Producent"; value: page.vendorName
            onTapped: page.openPicker("Producent", "vendors", page.vendorId,
                function (id, name) { page.vendorId = id; page.vendorName = name })
        }
        FilterRow {
            label: "Status"; value: page.statusName
            onTapped: page.openPicker("Status", "statuses", page.statusId,
                function (id, name) { page.statusId = id; page.statusName = name })
        }
        FilterRow {
            label: "Miejsce"; value: page.placeName
            onTapped: page.openPicker("Miejsce", "storage-places", page.placeId,
                function (id, name) { page.placeId = id; page.placeName = name })
        }

        Label { text: "Zdjęcia"; color: "#aaa"; font.pixelSize: 13; Layout.topMargin: 4 }
        Segments {
            options: [{ id: "", name: "Wszystkie" }, { id: "true", name: "Ze zdjęciem" }, { id: "false", name: "Bez zdjęcia" }]
            current: page.hasPhotos
            onChosen: function (id) { page.hasPhotos = id }
        }

        Label { text: "Sortowanie"; color: "#aaa"; font.pixelSize: 13; Layout.topMargin: 4 }
        FilterRow {
            label: "Według"; value: page.sortName(page.sort)
            onTapped: {
                const picker = stack.push("PickerPage.qml", {
                    title: "Sortuj według", staticItems: page.sortOptions,
                    selectedId: page.sort, anyLabel: ""
                })
                picker.picked.connect(function (id, name) { page.sort = id })
            }
        }
        Segments {
            options: [{ id: "asc", name: "Rosnąco (A→Z)" }, { id: "desc", name: "Malejąco (Z→A)" }]
            current: page.order
            onChosen: function (id) { page.order = id }
        }

        Item { Layout.fillHeight: true }

        RowLayout {
            Layout.fillWidth: true
            spacing: 10
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 48
                radius: 6
                color: clearTap.pressed ? "#444" : "#333"
                Label { anchors.centerIn: parent; text: "Wyczyść"; color: "white"; font.pixelSize: 16 }
                MouseArea { id: clearTap; anchors.fill: parent; onClicked: page.clearAll() }
            }
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 48
                radius: 6
                color: applyTap.pressed ? "#0097a7" : "#00bcd4"
                Label { anchors.centerIn: parent; text: "Pokaż wyniki"; color: "black"; font.pixelSize: 16; font.bold: true }
                MouseArea {
                    id: applyTap
                    anchors.fill: parent
                    onClicked: {
                        page.applied({
                            typeId: page.typeId, typeName: page.typeName,
                            vendorId: page.vendorId, vendorName: page.vendorName,
                            statusId: page.statusId, statusName: page.statusName,
                            placeId: page.placeId, placeName: page.placeName,
                            hasPhotos: page.hasPhotos, sort: page.sort, order: page.order
                        })
                        stack.pop()
                    }
                }
            }
        }
    }
}
