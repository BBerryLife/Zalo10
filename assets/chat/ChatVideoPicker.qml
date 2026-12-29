import bb.cascades 1.4
import bb.cascades.pickers 1.0

FilePicker {
    type: FileType.Video
    mode: FilePickerMode.Picker
    title: qsTr("Select Video")
    onFileSelected: { chatViewPage.stageAttachment(selectedFiles[0], "video"); }
}
