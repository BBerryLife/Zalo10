import bb.cascades 1.4
import bb.cascades.pickers 1.0

FilePicker {
    type: FileType.Picture
    mode: FilePickerMode.Picker
    title: qsTr("Select Picture")
    onFileSelected: {
        chatViewPage.stageAttachment(selectedFiles[0], "photo");
        inputField.requestFocus();
    }
}
