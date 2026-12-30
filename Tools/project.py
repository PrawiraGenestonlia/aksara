"""Generate a conventional, dependency-free Xcode project and shared schemes."""
import hashlib, json, pathlib, plistlib
root=pathlib.Path(__file__).resolve().parents[1]
project=root/'Aksara.xcodeproj'
schemes=project/'xcshareddata'/'xcschemes'
schemes.mkdir(exist_ok=True,parents=True)
objects={}
def uid(key):return hashlib.sha256(key.encode()).hexdigest()[:24].upper()
def add(identifier,isa,**details):
    key=uid(identifier)
    objects[key]=dict(isa=isa,**details)
    return key
def configs(key,settings):
    ids=[]
    for mode in ['Debug','Release']:
        flags = ['DEBUG'] if mode == 'Debug' else []
        if key not in ('base', 'AksaraDrive'):
            flags.append('$(AKSARA_MUSIC_FLAG)')
        cfg=dict(settings,SWIFT_OPTIMIZATION_LEVEL='-Onone' if mode=='Debug' else '-O',SWIFT_ACTIVE_COMPILATION_CONDITIONS=' '.join(flags))
        if key == 'AksaraMac':
            # A rehearsal must never become the handler for the installed app.
            cfg['AKSARA_MAC_REDIRECT_SCHEME'] = ('local-aksara-phone-spotify' if mode == 'Release'
                                                  else 'local-aksara-debug-spotify')
        details = dict(name=mode,buildSettings=cfg)
        if key == 'base':
            details['baseConfigurationReference'] = reference('Config/Shared.xcconfig', 'text.xcconfig')
        ids.append(add(key+mode,'XCBuildConfiguration',**details))
    return add(key+'cfg','XCConfigurationList',buildConfigurations=ids,defaultConfigurationIsVisible=0,defaultConfigurationName='Release')
pkg=add('kit','XCLocalSwiftPackageReference',relativePath='Packages/AksaraKit')
children=[]
products=[]
targets=[]
def reference(path,kind):
    if uid(path) not in objects:
        children.append(add(path,'PBXFileReference',path=path,lastKnownFileType=kind,sourceTree='<group>'))
    return uid(path)
build_numbers={"Mac":"48","Phone":"48","TV":"48"}
prefix="$(AKSARA_BUNDLE_PREFIX)"
app_id="$(AKSARA_APP_ID)"
drive_group="$(AppIdentifierPrefix)"+app_id+".drive-display"
def drive_signing(folder,name):
    path=f'Apps/{folder}/{name}.entitlements'
    (root/path).write_bytes(plistlib.dumps({'keychain-access-groups':['$(AppIdentifierPrefix)$(PRODUCT_BUNDLE_IDENTIFIER)',drive_group]}))
    return path

def drive_widget():
    build_number=build_numbers["Phone"]
    name='AksaraDrive'
    files=['Apps/Drive/DriveWidget.swift','Apps/Drive/DriveControls.swift','Apps/Shared/Brand.swift']
    src=[add(name+f,'PBXBuildFile',fileRef=reference(f,'sourcecode.swift')) for f in files]
    phases=[add(name+'src','PBXSourcesBuildPhase',files=src,buildActionMask=2147483647,runOnlyForDeploymentPostprocessing=0),
            add(name+'link','PBXFrameworksBuildPhase',files=[],buildActionMask=2147483647,runOnlyForDeploymentPostprocessing=0)]
    info=dict(CFBundleDevelopmentRegion='en',CFBundleDisplayName='Aksara',CFBundleExecutable='$(EXECUTABLE_NAME)',CFBundleIdentifier='$(PRODUCT_BUNDLE_IDENTIFIER)',CFBundleName='$(PRODUCT_NAME)',CFBundlePackageType='XPC!',CFBundleShortVersionString='1.0',CFBundleVersion=build_number,AksaraDriveGroup=drive_group,NSExtension={'NSExtensionPointIdentifier':'com.apple.widgetkit-extension'})
    path='Apps/Drive/Info.plist'
    (root/path).write_bytes(plistlib.dumps(info))
    cfg=dict(SDKROOT='iphoneos',PRODUCT_NAME=name,AKSARA_PLATFORM_SUFFIX='.phone',PRODUCT_BUNDLE_IDENTIFIER=app_id+'.drive',INFOPLIST_FILE=path,SWIFT_VERSION='6.0',OTHER_SWIFT_FLAGS='$(inherited) -D DRIVE_EXTENSION',IPHONEOS_DEPLOYMENT_TARGET='18.0',TARGETED_DEVICE_FAMILY='1',SUPPORTS_MACCATALYST='NO',CODE_SIGN_STYLE='Automatic',SKIP_INSTALL='YES',APPLICATION_EXTENSION_API_ONLY='YES',CODE_SIGN_ENTITLEMENTS=drive_signing('Drive',name),LD_RUNPATH_SEARCH_PATHS='$(inherited) @executable_path/Frameworks @executable_path/../../Frameworks')
    product=add(name+'product','PBXFileReference',explicitFileType='wrapper.app-extension',path=name+'.appex',sourceTree='BUILT_PRODUCTS_DIR')
    products.append(product)
    widget=add(name,'PBXNativeTarget',name=name,productName=name,productReference=product,productType='com.apple.product-type.app-extension',buildConfigurationList=configs(name,cfg),buildPhases=phases,dependencies=[],packageProductDependencies=[])
    targets.append(widget)
    embed=add(name+'embed','PBXBuildFile',fileRef=product,settings={'ATTRIBUTES':['RemoveHeadersOnCopy']})
    return (add(name+'dependency','PBXTargetDependency',target=widget),
            add(name+'copy','PBXCopyFilesBuildPhase',name='Embed App Extensions',dstPath='',dstSubfolderSpec=13,files=[embed],buildActionMask=2147483647,runOnlyForDeploymentPostprocessing=0))

for platform,sdk,family in [('Mac','macosx',''),('TV','appletvos','3'),('Phone','iphoneos','1')]:
    build_number=build_numbers[platform]
    name='Aksara'+platform
    files=['Apps/Shared/Brand.swift','Apps/Shared/Stage.swift','Apps/Shared/Direction.swift'] + sorted(str(f.relative_to(root)) for f in (root/'Apps/Shared/Art').glob('*.swift')) + sorted(str(f.relative_to(root)) for f in (root/'Apps/Streaming').glob('*.swift'))
    if platform=='Phone':files+=['Apps/Drive/DriveControls.swift','Apps/Drive/CarPreferences.swift','Apps/Drive/DriveShortcut.swift']
    dependencies=[]
    src=[add(name+f,'PBXBuildFile',fileRef=reference(f,'sourcecode.swift')) for f in files]
    for shader in ('Light','Letterpress','Worlds'):
        src.append(add(name+shader+'Metal','PBXBuildFile',fileRef=reference('Apps/Shared/Art/'+shader+'.metal','sourcecode.metal')))
    resources=[add(name+f,'PBXBuildFile',fileRef=reference(f,'folder')) for f in ['Apps/Type','Apps/Language']]
    resources.append(add(name+'Privacy','PBXBuildFile',fileRef=reference('Apps/Shared/PrivacyInfo.xcprivacy','text.xml')))
    resources.append(add(name+'Veil','PBXBuildFile',fileRef=reference('Apps/Art.xcassets','folder.assetcatalog')))
    if platform=='Mac':resources.append(add('pipclock','PBXBuildFile',fileRef=reference('Apps/Mac/PictureClock.m4v','file')))
    if platform=='Mac':resources.append(add('macicon','PBXBuildFile',fileRef=reference('Apps/Mac/Resonance.icns','image.icns')))
    if platform=='TV':resources.append(add('tvicon','PBXBuildFile',fileRef=reference('Apps/TV/Assets.xcassets','folder.assetcatalog')))
    if platform=='Phone':resources.append(add('phoneworlds','PBXBuildFile',fileRef=reference('Apps/Phone/Worlds','folder')))
    if platform=='Phone':resources.append(add('phoneicon','PBXBuildFile',fileRef=reference('Apps/Phone/Assets.xcassets','folder.assetcatalog')))
    dep=add(name+'dep','XCSwiftPackageProductDependency',productName='AksaraServices',package=pkg)
    link=add(name+'link','PBXBuildFile',productRef=dep)
    phases=[add(name+kind,'PBX'+kind+'BuildPhase',files=items,buildActionMask=2147483647,runOnlyForDeploymentPostprocessing=0) for kind,items in [('Sources',src),('Resources',resources),('Frameworks',[link])]]
    info=dict(CFBundleDevelopmentRegion='en',CFBundleDisplayName='Aksara',CFBundleExecutable='$(EXECUTABLE_NAME)',CFBundleIdentifier='$(PRODUCT_BUNDLE_IDENTIFIER)',CFBundleName='Aksara',CFBundlePackageType='APPL',CFBundleShortVersionString='1.0',CFBundleVersion=build_number,AksaraLyricsAppID='$(AKSARA_LRCLIB_APP_ID)',AksaraSpotifyClientID='$(AKSARA_SPOTIFY_CLIENT_ID)',CFBundleURLTypes=[dict(CFBundleURLName='local.aksara.'+platform.lower()+'.spotify',CFBundleURLSchemes=['local-aksara-phone-spotify'])])
    cfg=dict(SDKROOT=sdk,PRODUCT_NAME=name,AKSARA_PLATFORM_SUFFIX='.'+platform.lower(),PRODUCT_BUNDLE_IDENTIFIER=app_id,INFOPLIST_FILE='Apps/'+platform+'/Info.plist',SWIFT_VERSION='6.0',SWIFT_APPROACHABLE_CONCURRENCY='YES',OTHER_SWIFT_FLAGS='$(inherited) -Xcc -DACCELERATE_NEW_LAPACK',MACOSX_DEPLOYMENT_TARGET='15.0',IPHONEOS_DEPLOYMENT_TARGET='18.0',TVOS_DEPLOYMENT_TARGET='18.0',CODE_SIGN_STYLE='Automatic',ENABLE_HARDENED_RUNTIME='YES')
    # Merge the usage description only into builds that include MusicKit.
    cfg.update(GENERATE_INFOPLIST_FILE='$(AKSARA_APPLE_MUSIC)',CURRENT_PROJECT_VERSION=build_number,
               MARKETING_VERSION='1.0',INFOPLIST_KEY_CFBundleName='Aksara',
               INFOPLIST_KEY_NSAppleMusicUsageDescription='$(AKSARA_MUSIC_USAGE_$(AKSARA_APPLE_MUSIC))')
    if family:
        cfg.update(TARGETED_DEVICE_FAMILY=family,SUPPORTS_MACCATALYST='NO')
        info.update(UILaunchScreen={'UIColorName':'StagePaper'},UIUserInterfaceStyle='Dark')
        if platform=='TV':cfg.update(ASSETCATALOG_COMPILER_APPICON_NAME='AksaraTV')
        if platform=='Phone':
            widget,embed=drive_widget()
            dependencies.append(widget)
            phases.append(embed)
            cfg.update(ASSETCATALOG_COMPILER_APPICON_NAME='AppIcon',CODE_SIGN_ENTITLEMENTS=drive_signing('Phone',name))
            info.update(CFBundleVersion=build_number,AksaraDriveGroup=drive_group,UIBackgroundModes=["audio"])
        if platform=='Phone':info.update(UISupportedInterfaceOrientations=['UIInterfaceOrientationPortrait','UIInterfaceOrientationLandscapeLeft','UIInterfaceOrientationLandscapeRight'])
    else:
        info['CFBundleURLTypes'][0]['CFBundleURLSchemes']=['$(AKSARA_MAC_REDIRECT_SCHEME)']
        info.update(CFBundleIconFile='Resonance.icns',NSPrincipalClass='NSApplication',NSHighResolutionCapable=True,
                    NSAppleEventsUsageDescription='Read the current song and playback time from Spotify on this Mac to show synced lyrics. Aksara sends no playback commands through Automation.',
                    LSApplicationCategoryType='public.app-category.entertainment')
        cfg.update(CODE_SIGN_ENTITLEMENTS='Apps/Mac/Aksara.entitlements')
    (root/cfg['INFOPLIST_FILE']).write_bytes(plistlib.dumps(info))
    product=add(name+'app','PBXFileReference',explicitFileType='wrapper.application',path=name+'.app',sourceTree='BUILT_PRODUCTS_DIR')
    products.append(product)
    target=add(name,'PBXNativeTarget',name=name,productName=name,productReference=product,productType='com.apple.product-type.application',buildConfigurationList=configs(name,cfg),buildPhases=phases,dependencies=dependencies,packageProductDependencies=[dep])
    targets.append(target)
    ref=f'<BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{target}" BuildableName="{name}.app" BlueprintName="{name}" ReferencedContainer="container:Aksara.xcodeproj"/>'
    test_action='<TestAction buildConfiguration="Debug" shouldAutocreateTestPlan="YES"/>'
    if platform in ('TV','Phone'):
        tvtests = platform=='TV'
        tests='AksaraTVRemoteTests' if tvtests else 'AksaraDriveTests'
        key='remote' if tvtests else 'drive'
        testpath='Tests/TV/RemoteTests.swift' if tvtests else 'Tests/Phone/DriveTests.swift'
        testfile=add(key+'Test','PBXBuildFile',fileRef=reference(testpath,'sourcecode.swift'))
        exhibit=add(key+'Exhibition','PBXBuildFile',fileRef=reference('Tests/Art/ExhibitionTests.swift','sourcecode.swift'))
        testsrc=add(key+'Src','PBXSourcesBuildPhase',files=[testfile,exhibit],buildActionMask=2147483647,runOnlyForDeploymentPostprocessing=0)
        runner=add(key+'Product','PBXFileReference',explicitFileType='wrapper.cfbundle',path=tests+'.xctest',sourceTree='BUILT_PRODUCTS_DIR')
        products.append(runner)
        target_link=add(key+'TargetLink','PBXTargetDependency',target=target)
        test_settings=configs(key+'Settings',dict(SDKROOT=sdk,PRODUCT_NAME=tests,PRODUCT_BUNDLE_IDENTIFIER=prefix+('.tv.remoteTests' if tvtests else '.phone.driveTests'),GENERATE_INFOPLIST_FILE='YES',SWIFT_VERSION='6.0',TARGETED_DEVICE_FAMILY=family,TEST_TARGET_NAME=name,CODE_SIGN_STYLE='Automatic',**({'TVOS_DEPLOYMENT_TARGET':'18.0'} if tvtests else {'IPHONEOS_DEPLOYMENT_TARGET':'27.0'})))
        test_target=add(tests,'PBXNativeTarget',name=tests,productName=tests,productReference=runner,productType='com.apple.product-type.bundle.ui-testing',buildConfigurationList=test_settings,buildPhases=[testsrc],dependencies=[target_link])
        targets.append(test_target)
        test_ref=f'<BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{test_target}" BuildableName="{tests}.xctest" BlueprintName="{tests}" ReferencedContainer="container:Aksara.xcodeproj"/>'
        test_action=f'<TestAction buildConfiguration="Debug"><Testables><TestableReference skipped="NO">{test_ref}</TestableReference></Testables><MacroExpansion>{ref}</MacroExpansion></TestAction>'
    (schemes/(name+'.xcscheme')).write_text(f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion="2700" version="1.7">
<BuildAction parallelizeBuildables="YES" buildImplicitDependencies="YES"><BuildActionEntries><BuildActionEntry buildForTesting="YES" buildForRunning="YES" buildForProfiling="YES" buildForArchiving="YES" buildForAnalyzing="YES">{ref}</BuildActionEntry></BuildActionEntries></BuildAction>
{test_action}
<LaunchAction buildConfiguration="Debug" launchStyle="0" useCustomWorkingDirectory="NO" allowLocationSimulation="NO"><BuildableProductRunnable runnableDebuggingMode="0">{ref}</BuildableProductRunnable></LaunchAction>
<ProfileAction buildConfiguration="Release"><BuildableProductRunnable runnableDebuggingMode="0">{ref}</BuildableProductRunnable></ProfileAction>
<AnalyzeAction buildConfiguration="Debug"/><ArchiveAction buildConfiguration="Release"/>
</Scheme>''')
(root/'Apps/Mac/Aksara.entitlements').write_bytes(plistlib.dumps({
    'com.apple.security.app-sandbox':True,
    'com.apple.security.network.client':True,
    'com.apple.security.automation.apple-events':True,
    # Spotify.sdef puts player position and current track in playback, and the
    # track's title, artist, album and duration in its read-only library group.
    'com.apple.security.scripting-targets':{'com.spotify.client':['com.spotify.playback','com.spotify.library']},
}))
base=configs('base',dict(ONLY_ACTIVE_ARCH='YES',CLANG_ENABLE_MODULES='YES',ENABLE_USER_SCRIPT_SANDBOXING='YES'))
prod=add('Products','PBXGroup',name='Products',children=products,sourceTree='<group>')
main=add('group','PBXGroup',children=children+[prod],sourceTree='<group>')
proj=add('project','PBXProject',mainGroup=main,productRefGroup=prod,compatibilityVersion='Xcode 15.0',targets=targets,packageReferences=[pkg],knownRegions=['en','Base'],developmentRegion='en',projectDirPath='',projectRoot='',buildConfigurationList=base)
def encode(o):
    if isinstance(o,dict):return '{\n'+''.join(f'{k} = {encode(v)};\n' for k,v in o.items())+'}'
    if isinstance(o,list):return '('+''.join(encode(v)+',' for v in o)+')'
    return json.dumps(o)
(project/'project.pbxproj').write_text('// !$*UTF8*$!\n'+encode(dict(archiveVersion=1,objectVersion=60,classes={},objects=objects,rootObject=proj)))
