source 'https://github.com/CocoaPods/Specs.git'

minVersion = '12.0'

platform :osx, minVersion

# cocoapods-prune-localizations doesn't appear to auto-detect pods properly, so using a manual list
supported_locales = ['Base', 'da', 'de', 'en', 'es', 'fr', 'it', 'ja', 'ko', 'nl', 'pt-BR', 'sv', 'tr', 'zh-Hans']
plugin 'cocoapods-prune-localizations', { :localizations => supported_locales }

target "SelfControl" do
    use_frameworks! :linkage => :static
    pod 'MASPreferences', '~> 1.1.4'
    pod 'TransformerKit', '~> 1.1.1'
    pod 'FormatterKit/TimeIntervalFormatter', '~> 1.8.0'
    pod 'LetsMove', '~> 1.24'
    pod 'Sentry', :git => 'https://github.com/getsentry/sentry-cocoa.git', :tag => '7.3.0'
    
    # Add test target
    target 'SelfControlTests' do
        inherit! :complete
    end
end

target "SelfControl Killer" do
    use_frameworks! :linkage => :static
    pod 'Sentry', :git => 'https://github.com/getsentry/sentry-cocoa.git', :tag => '7.3.0'
end

# we can't use_frameworks on these because they're command-line tools
# Sentry says we need use_frameworks, but they seem to work OK anyway?
target "SCKillerHelper" do
    pod 'Sentry', :git => 'https://github.com/getsentry/sentry-cocoa.git', :tag => '7.3.0'
end
target "selfcontrol-cli" do
    pod 'Sentry', :git => 'https://github.com/getsentry/sentry-cocoa.git', :tag => '7.3.0'
end
target "org.eyebeam.selfcontrold" do
    pod 'Sentry', :git => 'https://github.com/getsentry/sentry-cocoa.git', :tag => '7.3.0'
end

post_install do |pi|
   pi.pods_project.targets.each do |t|
       t.build_configurations.each do |bc|
           if Gem::Version.new(bc.build_settings['MACOSX_DEPLOYMENT_TARGET']) < Gem::Version.new(minVersion)
#            if bc.build_settings['MACOSX_DEPLOYMENT_TARGET'] == '8.0'
               bc.build_settings['MACOSX_DEPLOYMENT_TARGET'] = minVersion
           end
       end
   end

   # Patches for older pods that don't compile against the Xcode 26/27 SDKs
   # (Darwin module submodules Availability/xlocale were removed; Sentry's
   # C++ crash monitor relies on transitive <exception> includes).
   pod_root = File.expand_path('Pods', __dir__)
   {
     'TransformerKit/Sources/NSValueTransformerName.h' => [
       ['@import Darwin.Availability;', '#include <Availability.h>'],
     ],
     'TransformerKit/Sources/NSValueTransformer+TransformerKit.m' => [
       ['@import Darwin.Availability;', '#include <Availability.h>'],
     ],
     'TransformerKit/Sources/TTTDateTransformers.m' => [
       ['@import Darwin.C.xlocale;', '#include <xlocale.h>'],
     ],
     'Sentry/Sources/SentryCrash/Recording/Monitors/SentryCrashMonitor_CPPException.cpp' => [
       ['#include <cxxabi.h>', "#include <exception>\n#include <cxxabi.h>"],
     ],
     'Sentry/Sources/SentryCrash/Recording/Tools/SentryCrashMachineContext.c' => [
       ['#include <mach/mach.h>', "#include <mach/mach.h>\n#include <sys/_types/_ucontext64.h>"],
     ],
   }.each do |relative_path, substitutions|
     path = File.join(pod_root, relative_path)
     next unless File.exist?(path)
     File.chmod(0644, path) # pod sources are installed read-only
     contents = File.read(path)
     substitutions.each do |from, to|
       contents = contents.gsub(from, to)
     end
     File.write(path, contents)
   end

   # Newer Xcode no longer creates a top-level en.lproj symlink inside the
   # versioned MASPreferences framework, but the generated copy-resources
   # script still expects it. Point it at the real path instead.
   %w[Pods-SelfControl Pods-SelfControlTests].each do |pod_target|
     resources_script = File.join(pod_root, 'Target Support Files', pod_target, "#{pod_target}-resources.sh")
     next unless File.exist?(resources_script)
     File.chmod(0755, resources_script) # pod sources are installed read-only; keep the exec bit
     script = File.read(resources_script)
     script = script.gsub(
       '${BUILT_PRODUCTS_DIR}/MASPreferences/MASPreferences.framework/en.lproj/MASPreferencesWindow.nib',
       '${BUILT_PRODUCTS_DIR}/MASPreferences/MASPreferences.framework/Versions/Current/Resources/en.lproj/MASPreferencesWindow.nib'
     )
     File.write(resources_script, script)
   end
end
