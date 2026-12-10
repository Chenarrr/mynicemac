import CoreMedia
import Testing
import VideoToolbox

/// Whether this Mac has a hardware video encoder. Hosted CI Macs are virtual
/// machines without the media engine, and there an encode stalls instead of
/// failing, so the tests that write video skip rather than hang the run.
let canEncodeVideo: Bool = {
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
