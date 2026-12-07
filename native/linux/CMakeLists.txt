cmake_minimum_required(VERSION 3.22)
project(SolviaNative VERSION 3.15.1 LANGUAGES CXX)
set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)
find_package(OpenSSL REQUIRED COMPONENTS Crypto)
set(draft_sources ClinicalDraftStore.cpp ClinicalDraftStore.h)
find_package(Qt6 6.4 REQUIRED COMPONENTS Quick QuickControls2 Network PrintSupport)
qt_add_executable(solvia-native
    main.cpp
    ApiBridge.h
    ApiBridge.cpp
    ${draft_sources}
)
set(LEMVORI_NATIVE_VERSION "${PROJECT_VERSION}+182056")
file(WRITE "${CMAKE_CURRENT_BINARY_DIR}/lemvori-version.txt" "${LEMVORI_NATIVE_VERSION}\n")
target_compile_definitions(solvia-native PRIVATE LEMVORI_NATIVE_VERSION="${LEMVORI_NATIVE_VERSION}")
set(brand_png "${CMAKE_CURRENT_SOURCE_DIR}/brand.png")
if(WIN32)
    enable_language(RC)
    target_include_directories(solvia-native PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}")
    target_sources(solvia-native PRIVATE Brand.rc)
endif()
set_source_files_properties("${brand_png}" PROPERTIES QT_RESOURCE_ALIAS "brand.png")
qt_add_resources(solvia-native "solvia_qml" PREFIX "/"
    FILES PublisherKeySetup.qml CareVisuals.js CareTheme.js CareIcon.qml CareButton.qml CareStatus.qml CareMetric.qml ShiftCompletionDialog.qml CareTextField.qml CareTextArea.qml CareComboBox.qml UpdatesDialog.qml Main.qml AdminWorkspace.qml OperationsWorkspace.qml DocumentsDialog.qml RecoveryDialog.qml RegistrationDialog.qml CenterSettingsDialog.qml LicenseOnboarding.qml OnlineSubscriptionPanel.qml PrintableFormsDialog.qml PatientRequestsDialog.qml PatientTimeline.qml PatientRehabDialog.qml ClinicianWorkspace.qml "${brand_png}"
)
target_link_libraries(solvia-native PRIVATE
    Qt6::Quick Qt6::QuickControls2 Qt6::Network Qt6::PrintSupport OpenSSL::Crypto
)
set_target_properties(solvia-native PROPERTIES
    OUTPUT_NAME solvia-native
    WIN32_EXECUTABLE TRUE
)
install(TARGETS solvia-native RUNTIME DESTINATION bin)

include(CTest)
if(BUILD_TESTING)
    qt_add_executable(lemvori-native-refresh-check ../../tests/native-qt-refresh.cpp ApiBridge.cpp ApiBridge.h ${draft_sources})
    target_include_directories(lemvori-native-refresh-check PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
    target_link_libraries(lemvori-native-refresh-check PRIVATE Qt6::Network Qt6::Gui Qt6::PrintSupport OpenSSL::Crypto)
    qt_add_executable(lemvori-native-workflow-check ../../tests/native-qt-workflow.cpp ApiBridge.cpp ApiBridge.h ${draft_sources})
    target_include_directories(lemvori-native-workflow-check PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
    target_link_libraries(lemvori-native-workflow-check PRIVATE Qt6::Network Qt6::Gui Qt6::PrintSupport OpenSSL::Crypto)
    qt_add_executable(lemvori-native-ui-check ../../tests/native-qt-ui.cpp ApiBridge.cpp ApiBridge.h ${draft_sources})
    target_compile_definitions(lemvori-native-ui-check PRIVATE LEMVORI_NATIVE_VERSION="${LEMVORI_NATIVE_VERSION}")
    target_include_directories(lemvori-native-ui-check PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
    target_link_libraries(lemvori-native-ui-check PRIVATE Qt6::Quick Qt6::QuickControls2 Qt6::Network Qt6::PrintSupport OpenSSL::Crypto)
    qt_add_resources(lemvori-native-ui-check "native_ui_test" PREFIX "/" FILES PublisherKeySetup.qml CareVisuals.js CareTheme.js CareIcon.qml CareButton.qml CareStatus.qml CareMetric.qml ShiftCompletionDialog.qml CareTextField.qml CareTextArea.qml CareComboBox.qml UpdatesDialog.qml Main.qml AdminWorkspace.qml OperationsWorkspace.qml DocumentsDialog.qml RecoveryDialog.qml RegistrationDialog.qml CenterSettingsDialog.qml LicenseOnboarding.qml OnlineSubscriptionPanel.qml PrintableFormsDialog.qml PatientRequestsDialog.qml PatientTimeline.qml PatientRehabDialog.qml ClinicianWorkspace.qml "${brand_png}")
endif()
