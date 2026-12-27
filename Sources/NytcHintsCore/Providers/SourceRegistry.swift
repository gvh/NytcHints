/// The selectable hint sources. The raw value is the command-line name.
/// To add a source, create a type conforming to `HintSource` and add a case here.
public enum SourceName: String, CaseIterable, Sendable {
    case cnet
    case mash
    case tech
    case nerd

    public var source: any HintSource {
        switch self {
        case .cnet: CNETSource()
        case .mash: MashableSource()
        case .tech: TechRadarSource()
        case .nerd: NerdschalkSource()
        }
    }
}
