set(SPEECH_ASSETS "${CMAKE_CURRENT_LIST_DIR}/../.dart_tool/windows_speech")
set(SPEECH_READY "${SPEECH_ASSETS}/vosk-0.3.45-ru-0.22.ready")

function(EXPAND_SPEECH_ARCHIVE NAME URL SHA256)
  set(ARCHIVE "${SPEECH_ASSETS}/${NAME}")
  file(DOWNLOAD "${URL}" "${ARCHIVE}"
    EXPECTED_HASH "SHA256=${SHA256}" TLS_VERIFY ON TIMEOUT 300 INACTIVITY_TIMEOUT 45)
  execute_process(COMMAND "${CMAKE_COMMAND}" -E tar xf "${ARCHIVE}"
    WORKING_DIRECTORY "${SPEECH_ASSETS}" RESULT_VARIABLE EXTRACT_RESULT)
  if(NOT EXTRACT_RESULT STREQUAL "0")
    message(FATAL_ERROR "Could not extract ${NAME}")
  endif()
endfunction()

if(NOT EXISTS "${SPEECH_READY}")
  file(MAKE_DIRECTORY "${SPEECH_ASSETS}")
  expand_speech_archive("vosk-win.zip"
    "https://files.pythonhosted.org/packages/c0/4c/deb0861f7da9696f8a255f1731bb73e9412cca29c4b3888a3fcb2a930a59/vosk-0.3.45-py3-none-win_amd64.whl"
    "6994ddc68556c7e5730c3b6f6bad13320e3519b13ce3ed2aa25a86724e7c10ac")
  expand_speech_archive("vosk-model-small-ru-0.22.zip"
    "https://alphacephei.com/vosk/models/vosk-model-small-ru-0.22.zip"
    "961d5ff98a17f4aa6de69864d0aa71fa5bac682301d2b5d17a3f24c5c99a46d4")
  file(WRITE "${SPEECH_READY}" "")
endif()
