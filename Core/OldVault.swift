import Foundation

// A vault as build 1.0.19 wrote it, the only one before there were a Trash for items and rules for several
// devices. It has no `own` and no `good`, and its photos do not say when they came in. Everything else is
// the same and stays exactly as it is.
enum OldVault {
    static func fits(_ json: JSON) -> Bool {
        guard let fields = json.fields else { return false }
        return fields["device"] != nil && fields["seen"] != nil && fields["items"] != nil && fields["own"] == nil && fields["good"] == nil
    }
    static func broughtUp(_ json: JSON) -> JSON {
        guard fits(json), var fields = json.fields else { return json }
        (fields["own"],fields["good"]) = (Own().json,.list([]))
        fields["items"] = .list((fields["items"]?.items ?? []).map(item))
        return .object(fields)
    }
    // There was one device, so nothing in here was ever made apart. All photos of an item get the moment of its
    // oldest change. They keep their order, and whatever is added later knows of them.
    private static func item(_ json: JSON) -> JSON {
        guard var fields = json.fields, let photos = fields["photos"]?.items else { return json }
        let changes = ((fields["text"]?.items ?? [])+(fields["place"]?.items ?? [])+photos.flatMap { $0.fields?["state"]?.items ?? [] }).compactMap { try? Change($0) }
        guard let first = changes.min(by:{ $0.mark < $1.mark }) else { return json }
        fields["photos"] = .list(photos.enumerated().map { order,photo in
            guard var entry = photo.fields, entry["added"] == nil else { return photo }
            entry["added"] = Added(mark:first.mark,seen:first.seen,order:order).json
            // One that cannot be read stays as it is, as every other time.
            return (try? PhotoEntry(.object(entry))) == nil ? photo : .object(entry)
        })
        return .object(fields)
    }
}
