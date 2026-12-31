// Build-time Objective-C class & sensitive selector obfuscation.
// Force-included via `-include Sources/XYZObfuscate.h` so source readability
// stays intact while Mach-O __objc_classname / __objc_methname reveal no
// internal class or licensing method names.
#ifndef XYZ_OBFUSCATE_H
#define XYZ_OBFUSCATE_H

// Internal Objective-C class names
#define XYZLicenseManager                   _k8a1m
#define XYZActivationViewController         _k8b2n
#define DMGPanelController                  _k8c3p
#define XYZFeaturesViewController           _k8d4q
#define XYZAdvanced                         _k8e5r
#define XYZI2                               _k8f6s
#define IL2CPPBridge                        _k8g7t
#define XYZRequestFilter                    _k8h8u
#define XYZFloatingMenuButton               _k8j9v
#define XYZGrantRow                         _k8k0w
#define XYZEquipmentEditViewController      _k8m1x
#define XYZEquipmentListViewController      _k8n2y
#define XYZEquipmentSlotPickerViewController _k8p3z
#define XYZEquipmentMultiSlotViewController _k8q4a
#define XYZSkinListViewController           _k8r5b
#define XYZCardListViewController           _k8s6c
#define XYZCardOptionPickerViewController   _k8t7d
#define XYZUICardButton                     _k8u8e
#define XYZRoleTiesViewController           _k8v9f
#define XYZCloudUploadViewController        _k8w0g
#define XYZConfigVault                      _k8x1h
#define XYZZecterCardCell                   _k8y2j
#define XYZZecterListViewController         _k8z3k
#define XYZZecterEditViewController         _k8a4m
#define XYZZecterSlotPickerViewController   _k8b5n
#define XYZZecterBatchSlotViewController    _k8c6p
#define XYZZecterActiveSkillPickerViewController _k8d7q
#define XYZRuneCardCell                     _k8e8r
#define XYZRuneListViewController           _k8f9s
#define XYZRuneEditViewController           _k8g0t
#define XYZRuneSlotPickerViewController     _k8h1u
#define XYZRuneBatchSlotViewController      _k8j2v
#define XYZEquipmentCardCell                _k8k3w

// Sensitive licensing & gate selectors (unique to this dylib, never UIKit/Foundation)
#define hasFeature                          _m7a1
#define hasFreshOnlineCheck                 _m7b2
#define canGrantItemID                      _m7c3
#define installOfflineLicense               _m7d4
#define verifyToken                         _m7e5
#define loadStoredLicense                   _m7f6
#define clearLicense                        _m7g7
#define refreshHeartbeat                    _m7h8
#define markOnlineCheckFresh                _m7j9
#define markOnlineVerifiedWithFeatures      _m7k0
#define completeClockMigrationIfNeeded      _m7m1
#define stableDeviceID                      _m7n2
#define serverURL                           _m7p3
#define trustedNow                          _m7q4
#define copyPublicKey                       _m7r5
#define startGuestTrial                     _m7s6
#define refreshGuestState                   _m7t7
#define setServerTimeOffset                 _m7u8
#define licenseRemainingDescription         _m7v9
#define guestSecondsRemaining               _m7w0
#define guestRemainingDescription           _m7x1
#define grantItemID                         _m7y2
#define storedLicenseToken                  _m7z3
#define handleServerInvalidationCode        _m8a4
#define noteVerifiedServerTime              _m8b5
#define ensureFreshIfNeeded                 _m8c6
#define forceRefreshWithCompletion          _m8d7
#define clearVault                          _m8e8
#define hasValidBasePayload                 _m8f9
#define hasAdvancedPayload                  _m8g0
#define grantMeta                           _m8h1
#define advArrayForKey                      _m8j2
#define advDictForKey                       _m8k3
#define advClassForKey                      _m8m4
#define advHoldersForKey                    _m8n5
#define advMethodForKey                     _m8p6
#define advFieldForKey                      _m8q7
#define advSkinNameForID                    _m8r8
#define advGlobalHolders                    _m8s9
#define advEquipLabels                      _m8t0
#define advEslotLabels                      _m8u1
#define advEslotPrefix                      _m8v2
#define advCardPresetTargets                _m8w3
#define advCardPresetPool3Offset            _m8x4
#define advCardPoolRules                    _m8y5
#define advRoleFieldList                    _m8z6
#define tiesLevelsForRoleID                 _m8a7
#define changeNotificationName              _m8b8
#define itemNameForID                       _m8c9
#define XYZLicenseErrorDomain               _g9a1

// Hidden C anti-hook symbols
#define _ox_sec_gate_token                  _c9b2
#define _ox_sec_grant_token                 _c9c3
#define _ox_sec_deny_attach                 _c9d4
#define _ox_sec_text_seal_token             _c9e5
#define _ox_sec_init_seal                   _c9f6
#define _ox_sec_copy_pubkey                 _c9g7
#define _ox_cfg_hkdf_sha256                 _c9h8
#define _ox_cfg_ct_equal                    _c9j9

#endif
