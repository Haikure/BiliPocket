add_rules('mode.release', 'mode.debug', 'mode.releasedbg')

set_languages('cxx17', 'c11')
set_warnings('all')
set_exceptions('cxx')

add_requires('qr-code-generator-cpp', {configs = {pic = true}})

if is_mode('releasedbg') then
    set_symbols('debug')
    set_optimize('fast')
end

target('bili_plugin')
    set_kind('shared')
    add_rules('qt.shared')
    add_packages('qr-code-generator-cpp')

    add_files('src/**.cpp')
    add_files('src/**.h')
    add_files('src/api/sms_web.qrc')
    add_includedirs('src')
    add_syslinks('dl')

    add_frameworks(
        'QtCore',
        'QtQuick',
        'QtQml',
        'QtNetwork',
        'QtMultimedia',
        'QtGui'
    )
