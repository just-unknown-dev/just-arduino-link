#
# To learn more about a Podspec see http://guides.cocoapods.org/syntax/podspec.html.
#
Pod::Spec.new do |s|
  s.name             = 'just_arduino_link'
  s.version          = '0.0.1'
  s.summary          = 'High-performance Flutter package for Arduino communication via BLE on iOS.'
  s.description      = <<-DESC
A Flutter plugin providing zero-latency Arduino communication using CoreBluetooth
for BLE serial connections with COBS packet framing.
                       DESC
  s.homepage         = 'https://github.com/justarduino/just_arduino_link'
  s.license          = { :file => '../LICENSE' }
  s.author           = { 'Just Arduino' => 'info@justarduino.com' }
  s.source           = { :path => '.' }
  s.source_files     = 'Classes/**/*'
  s.dependency 'Flutter'
  s.platform         = :ios, '12.0'

  # Flutter.framework does not contain a i386 slice.
  s.pod_target_xcconfig = {
    'DEFINES_MODULE' => 'YES',
    'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386',
    'SWIFT_VERSION' => '5.0'
  }
  s.swift_version = '5.0'
  
  # Privacy manifest for CoreBluetooth usage
  s.resource_bundles = {
    'just_arduino_link_privacy' => ['Resources/PrivacyInfo.xcprivacy']
  }
end
