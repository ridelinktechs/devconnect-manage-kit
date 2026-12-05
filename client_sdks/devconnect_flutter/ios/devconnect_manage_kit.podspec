Pod::Spec.new do |s|
  s.name             = 'devconnect_manage_kit'
  s.version          = '0.0.1'
  s.summary          = 'DevConnect Manage Kit: native crash reports for the DevConnect desktop.'
  s.description      = <<-DESC
Passes the crash diagnostics MetricKit delivers to the DevConnect Flutter SDK.
                       DESC
  s.homepage         = 'https://github.com/ridelinktechs/devconnect-manage-kit'
  s.license          = { :file => '../LICENSE' }
  s.author           = { 'ridelinktechs' => 'https://github.com/ridelinktechs' }
  s.source           = { :path => '.' }
  s.source_files     = 'devconnect_manage_kit/Sources/devconnect_manage_kit/**/*.swift'
  s.dependency 'Flutter'
  s.platform = :ios, '13.0'
  s.weak_frameworks = 'MetricKit'

  # Flutter.framework does not contain a i386 slice.
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES', 'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386' }
  s.swift_version = '5.0'
end
