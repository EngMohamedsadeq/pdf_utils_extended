Pod::Spec.new do |s|
  s.name             = 'pdf_utils_extended'
  s.version          = '1.0.0'
  s.summary          = 'Flutter plugin for native Android & iOS PDF compression, manipulation, encryption, text extraction, viewing, and invoices.'
  s.description      = <<-DESC
Flutter plugin for native Android & iOS PDF compression, merge, split, page manipulation, encryption, watermarking, text extraction, viewing, and invoices.
                       DESC
  s.homepage         = 'https://github.com/EngMohamedsadeq/pdf_utils_extended'
  s.license          = { :file => '../LICENSE' }
  s.author           = { 'BiplobORG' => 'biplob2055bd@gmail.com' }
  s.source           = { :path => '.' }
  s.source_files = 'Classes/**/*'
  s.dependency 'Flutter'
  s.platform = :ios, '13.0'

  # Flutter.framework does not contain a i386 slice.
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES', 'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386' }
  s.swift_version = '5.0'
end
