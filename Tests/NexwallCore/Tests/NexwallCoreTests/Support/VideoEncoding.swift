import CoreMedia
import Testing
import VideoToolbox

/// Whether this Mac can really encode video. Hosted CI Macs are virtual
/// machines: VideoToolbox may still report an encoder there, yet an encode
/// stalls instead of failing, so a VM never counts and the tests that write
/// video skip rather than hang the run.
let canEncodeVideo: Bool = {
    var inVM: Int32 = 0
    var size = MemoryLayout<Int32>.size
    if sysctlbyname("kern.hv_vmm_present", &inVM, &size, nil, 0) == 0, inVM == 1 { return false }
    let spec = [kVTVideoEncoderSpecification_RequireHardwareAcceleratedVideoEncoder: kCFBooleanTrue] as CFDictionary
    var encoderID: CFString?
    var properties: CFDictionary?
    return VTCopySupportedPropertyDictionaryForEncoder(
        width: 640, height: 360, codecType: kCMVideoCodecType_HEVC, encoderSpecification: spec,
        encoderIDOut: &encoderID, supportedPropertiesOut: &properties) == noErr
}()

extension Trait where Self == ConditionTrait {
    /// For a test that writes video: runs only where a hardware encoder exists.
    static var needsVideoEncoder: Self {
        .enabled(if: canEncodeVideo, "needs a hardware video encoder")
    }
}
