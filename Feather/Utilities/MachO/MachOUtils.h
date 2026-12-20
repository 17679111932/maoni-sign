//
//  MachOUtils.h
//  Feather
//
//  Created by samara on 12.06.2025.
//

@import Darwin;
@import Foundation;
@import MachO;

NSString *LCPatchMachOFixupARM64eSlice(const char *path);
NSString *LCPatchMachOForSDK26(const char *path);
NSData *LCGetMachOEntitlements(const char *path);
/// 分析并修复 MachO 内越狱依赖的动态库加载路径：把硬编码绝对路径改为 @rpath 相对路径。
/// 返回修改报告（每处一行）；没有需要修复的项时返回 nil。
NSString *LCFixJailbreakDependencies(const char *path);
