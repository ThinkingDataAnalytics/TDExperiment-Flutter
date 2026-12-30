Pod::Spec.new do |s|
  s.name             = 'td_experiment'
  s.version          = '1.0.0'
  s.summary          = 'ThinkingData experiments for Flutter.'
  s.description      = 'Fetch feature values and report experiment exposure using TDExperiment.'
  s.homepage         = 'https://www.thinkingdata.cn'
  s.license          = { :file => '../LICENSE' }
  s.author           = { 'ThinkingData' => 'sdk@thinkingdata.cn' }
  s.source           = { :path => '.' }
  s.source_files     = 'td_experiment/Sources/td_experiment/**/*.{h,m}'
  s.public_header_files = 'td_experiment/Sources/td_experiment/include/**/*.h'
  s.platform         = :ios, '12.0'
  s.dependency 'Flutter'
  s.dependency 'TDExperiment', '1.0.3'
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES' }
end
