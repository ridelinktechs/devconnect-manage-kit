# The native iOS SDK (client_sdks/devconnect-ios) as a CocoaPod. It sits at
# the repo root, beside Package.swift, so `pod 'DevConnect', :git => ...`
# finds it. Releases are tagged `ios-<version>`, apart from the desktop's
# `v<version>` tags.
#
# Swift Package Manager builds the fatal-signal handlers as their own C module,
# DevConnectSignals; here they're compiled into the DevConnect module, so
# CrashReporter's `import DevConnectSignals` is skipped.
Pod::Spec.new do |s|
  s.name             = 'DevConnect'
  s.version          = '1.0.0'
  s.summary          = 'Debug native iOS apps in the DevConnect Manage Tool desktop app.'
  s.description      = <<~DESC
    Logs, network, state, storage, databases, crashes, performance and the
    layout inspector of a Swift or Objective-C app (UIKit or SwiftUI), shown
    live in the DevConnect Manage Tool desktop app over the local network.
  DESC
  s.homepage         = 'https://github.com/ridelinktechs/devconnect-manage-kit'
  s.license          = { :type => 'MIT', :file => 'client_sdks/devconnect-ios/LICENSE' }
  s.author           = { 'ridelinktechs' => 'https://github.com/ridelinktechs' }
  s.source           = {
    :git => 'https://github.com/ridelinktechs/devconnect-manage-kit.git',
    :tag => "ios-#{s.version}"
  }

  s.ios.deployment_target = '15.0'
  s.swift_versions        = ['5.0']

  s.source_files = [
    'client_sdks/devconnect-ios/Sources/DevConnect/**/*.swift',
    'client_sdks/devconnect-ios/Sources/DevConnectSignals/**/*.{c,h}'
  ]
  s.public_header_files = 'client_sdks/devconnect-ios/Sources/DevConnectSignals/include/*.h'
  s.frameworks = 'Foundation', 'UIKit', 'Network', 'CryptoKit'
  s.libraries  = 'sqlite3'
end
