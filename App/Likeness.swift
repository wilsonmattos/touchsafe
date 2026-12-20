import SwiftUI

// A small drawing of the thing itself: a card, a passport, a license. It is known by its shape
// and color, and nothing on it comes from the saved pictures, so it may be seen at any time. It stands in where there is no front picture.
struct Likeness: View {
    enum Face { case front, back, inside }          // inside: the open passport
    let item: Item, face: Face
    init(_ item: Item,_ face: Face = .front) { self.item = item; self.face = face }
    var body: some View {
        GeometryReader { space in
            let u = space.size.width/100
            drawing(u).frame(width:space.size.width,height:space.size.height,alignment:.topLeading).clipped().clipShape(shape(u))
                .overlay(shape(u).strokeBorder(.black.opacity(0.10),lineWidth:max(0.5,u*0.4)))
                .overlay(shape(u).strokeBorder(LinearGradient(colors:[.white.opacity(0.45),.white.opacity(0)],startPoint:.top,endPoint:.center),lineWidth:max(0.5,u*0.5)))
        }
        .aspectRatio(ratio,contentMode:.fit)
        .accessibilityHidden(true)
    }
    private var tall: Bool { item.kind == .passport && face == .front || item.kind == .note }
    private var ratio: CGFloat { face == .inside ? 1.42 : item.kind == .passport ? 0.71 : item.kind == .note ? 0.8 : item.kind == .bank && face == .front ? 2.1 : 1.586 }
    private func shape(_ u: CGFloat) -> UnevenRoundedRectangle {
        let r = (tall ? 8 : 6)*u
        // A booklet is round only where it opens.
        return item.kind == .passport && face == .front
            ? UnevenRoundedRectangle(topLeadingRadius:r*0.4,bottomLeadingRadius:r*0.4,bottomTrailingRadius:r,topTrailingRadius:r,style:.continuous)
            : UnevenRoundedRectangle(topLeadingRadius:r,bottomLeadingRadius:r,bottomTrailingRadius:r,topTrailingRadius:r,style:.continuous)
    }
    static func colors(_ item: Item) -> Theme.Body {
        switch item.kind {
        case .card: return Theme.cards[Int(item.id.uuid.15) % Theme.cards.count]
        case .license: return Theme.license
        case .passport: return Theme.passport
        case .insurance: return Theme.insurance
        case .membership: return Theme.member
        case .note: return Theme.note
        case .bank: return Theme.cards[3]
        case .vehicle: return Theme.cards[4]
        case .socialSecurity: return Theme.cards[0]
        case .otherID: return Theme.member
        }
    }
    private var colors: Theme.Body { Self.colors(item) }
    private var ground: LinearGradient { LinearGradient(colors:[colors.light,colors.deep],startPoint:.topLeading,endPoint:.bottomTrailing) }
    private var sheet: LinearGradient { LinearGradient(colors:[Theme.sheet,Theme.sheetDeep],startPoint:.topLeading,endPoint:.bottomTrailing) }

    @ViewBuilder private func drawing(_ u: CGFloat) -> some View {
        switch (item.kind,face) {
        case (.passport,.front): booklet(u)
        case (.passport,_): page(u)
        case (.note,_): note(u)
        case (.license,.front): license(u)
        case (.insurance,.front): insurance(u)
        case (.bank,.front): check(u)
        case (.socialSecurity,.front): seal(u)
        case (.otherID,.front), (.vehicle,.front): idCard(u)
        case (_,.back): back(u)
        default: card(u)
        }
    }
    private func line(_ u: CGFloat,_ width: CGFloat,_ height: CGFloat = 4,_ color: Color = Theme.print) -> some View {
        Capsule().fill(color).frame(width:width*u,height:height*u)
    }
    // MARK: cards
    // Each bank card has a color, a shape and the first letter of its name. So two cards differ
    // also for somebody who does not tell their colors apart.
    private func card(_ u: CGFloat) -> some View {
        ZStack(alignment:.topLeading) {
            ground
            light(u)
            line(u,30,6,.white.opacity(0.92)).offset(x:8*u,y:8*u)
            chip(u).offset(x:8*u,y:23*u)
            HStack(spacing:4*u) { ForEach(amex ? [13,20,17] : [14,14,14,14],id:\.self) { line(u,CGFloat($0),5,.white.opacity(0.75)) } }.offset(x:8*u,y:48*u)
            if let letter = letter {
                Text(letter).font(.system(size:21*u,weight:.bold)).foregroundStyle(.white).shadow(color:.black.opacity(0.35),radius:1.2*u)
                    .frame(width:30*u,height:24*u,alignment:.trailing).offset(x:62*u,y:4*u)
            }
        }
    }
    private var letter: String? { CardWords.edges(item.title).first(where:{ $0.isLetter || $0.isNumber }).map { String($0).uppercased() } }
    // One large light thing.
    @ViewBuilder private func light(_ u: CGFloat) -> some View {
        if amex {                                   // an arch
            Circle().fill(.white.opacity(0.14)).frame(width:92*u,height:92*u).offset(x:4*u,y:24*u)
            Circle().fill(.white.opacity(0.12)).frame(width:60*u,height:60*u).offset(x:20*u,y:42*u)
        } else {
            switch Int(item.id.uuid.14) % 4 {
            case 0:                                 // a wide band from corner to corner
                Rectangle().fill(.white.opacity(0.17)).frame(width:150*u,height:20*u).rotationEffect(.degrees(-32)).offset(x:-16*u,y:24*u)
                Rectangle().fill(.white.opacity(0.10)).frame(width:150*u,height:9*u).rotationEffect(.degrees(-32)).offset(x:-3*u,y:47*u)
            case 1:                                 // rings
                ForEach([88,60,32] as [CGFloat],id:\.self) { d in
                    Circle().stroke(.white.opacity(0.26),lineWidth:5*u).frame(width:d*u,height:d*u).offset(x:(92-d/2)*u,y:(63-d/2)*u)
                }
            case 2:                                 // a hill
                Ellipse().fill(.white.opacity(0.15)).frame(width:150*u,height:70*u).offset(x:14*u,y:34*u)
            default:                                // two circles
                Circle().fill(.white.opacity(0.13)).frame(width:92*u,height:92*u).offset(x:42*u,y:-44*u)
                Circle().fill(.white.opacity(0.10)).frame(width:60*u,height:60*u).offset(x:66*u,y:20*u)
            }
        }
    }
    private var amex: Bool { CardWords.isAmex(item[.number]) }
    private func chip(_ u: CGFloat) -> some View {
        RoundedRectangle(cornerRadius:2.6*u,style:.continuous).fill(LinearGradient(colors:[Theme.gold,Theme.goldDeep],startPoint:.topLeading,endPoint:.bottomTrailing))
            .frame(width:16*u,height:12.5*u)
            .overlay { HStack(spacing:4.2*u) { ForEach(0..<2,id:\.self) { _ in Rectangle().fill(.black.opacity(0.22)).frame(width:0.7*u) } } }
    }
    private func back(_ u: CGFloat) -> some View {
        ZStack(alignment:.topLeading) {
            if item.kind == .card || item.kind == .membership { ground } else { sheet }
            Rectangle().fill(Theme.strip).frame(width:100*u,height:13*u).offset(y:7*u)
            HStack(spacing:0) {
                Rectangle().fill(Theme.sheet).frame(width:58*u,height:11*u)
                Rectangle().fill(Theme.sheetDeep).frame(width:15*u,height:11*u).overlay { line(u,9,3,Theme.strip.opacity(0.6)) }
            }
            .clipShape(RoundedRectangle(cornerRadius:1.6*u)).offset(x:8*u,y:27*u)
            VStack(alignment:.leading,spacing:3.4*u) {
                let color = item.kind == .card ? Color.white.opacity(0.55) : Theme.print
                line(u,62,2.8,color); line(u,48,2.8,color)
            }
            .offset(x:8*u,y:46*u)
        }
    }
    // MARK: documents
    private func person(_ u: CGFloat,_ width: CGFloat,_ height: CGFloat) -> some View {
        ZStack(alignment:.bottom) {
            colors.light.opacity(0.28)
            Ellipse().fill(colors.deep.opacity(0.85)).frame(width:width*0.86*u,height:height*0.62*u).offset(y:height*0.27*u)
            Circle().fill(colors.deep.opacity(0.85)).frame(width:width*0.44*u).offset(y:-height*0.40*u)
        }
        .frame(width:width*u,height:height*u)
        .clipShape(RoundedRectangle(cornerRadius:2.6*u,style:.continuous))
    }
    private func license(_ u: CGFloat) -> some View {
        ZStack(alignment:.topLeading) {
            sheet
            ground.frame(width:100*u,height:15*u)
            line(u,42,5,.white.opacity(0.95)).offset(x:7*u,y:5*u)
            person(u,26,33).offset(x:7*u,y:21.5*u)
            VStack(alignment:.leading,spacing:4.6*u) { line(u,46,5,colors.deep.opacity(0.75)); line(u,36,3.6); line(u,44,3.6); line(u,26,3.6) }.offset(x:40*u,y:23*u)
            Circle().fill(colors.light.opacity(0.35)).frame(width:10*u,height:10*u).offset(x:83*u,y:46*u)
        }
    }
    private func insurance(_ u: CGFloat) -> some View {
        ZStack(alignment:.topLeading) {
            sheet
            Circle().fill(ground).frame(width:74*u,height:74*u).offset(x:57*u,y:-34*u)
            Image(systemName:"cross.fill").font(.system(size:17*u,weight:.bold)).foregroundStyle(.white).offset(x:74*u,y:7*u)
            line(u,40,6,colors.deep.opacity(0.85)).offset(x:8*u,y:10*u)
            VStack(alignment:.leading,spacing:4.6*u) { line(u,34,3.6); line(u,46,3.6); line(u,62,3.6) }.offset(x:8*u,y:33*u)
        }
    }
    private func booklet(_ u: CGFloat) -> some View {
        ZStack {
            ground
            HStack(spacing:0) { Rectangle().fill(.black.opacity(0.20)).frame(width:7*u); Spacer(minLength:0) }
            VStack(spacing:0) {
                line(u,50,5.5,Theme.gold)
                Image(systemName:"globe").font(.system(size:50*u,weight:.light)).foregroundStyle(Theme.gold).padding(.vertical,14*u)
                line(u,34,4,Theme.gold)
                line(u,22,4,Theme.gold).padding(.top,5*u)
            }
            .offset(x:3*u)
        }
    }
    private func page(_ u: CGFloat) -> some View {
        ZStack(alignment:.topLeading) {
            sheet
            Circle().fill(colors.light.opacity(0.10)).frame(width:66*u,height:66*u).offset(x:46*u,y:-8*u)
            line(u,34,4.4,colors.deep.opacity(0.8)).offset(x:7*u,y:7*u)
            person(u,25,32).offset(x:7*u,y:16*u)
            VStack(alignment:.leading,spacing:4.4*u) { line(u,42,4.4,colors.deep.opacity(0.65)); line(u,34,3.2); line(u,48,3.2); line(u,26,3.2) }.offset(x:38*u,y:18*u)
            // Low enough to be whole on the iPad and quite out of view in the flat window of the phone.
            VStack(alignment:.leading,spacing:1.6*u) {
                ForEach(0..<2,id:\.self) { row in HStack(spacing:1.6*u) { ForEach(0..<17,id:\.self) { line(u,($0+row) % 5 == 3 ? 2 : 3.6,2.4,Theme.strip.opacity(0.55)) } } }
            }
            .offset(x:7*u,y:58.8*u)
        }
    }
    // Notes and files: a sheet with a clip.
    private func note(_ u: CGFloat) -> some View {
        ZStack(alignment:.topLeading) {
            sheet
            ground.frame(width:100*u,height:24*u)
            VStack(alignment:.leading,spacing:10*u) { line(u,64,6.5); line(u,72,6.5); line(u,50,6.5) }.offset(x:13*u,y:42*u)
            Image(systemName:"paperclip").font(.system(size:30*u,weight:.semibold)).foregroundStyle(Theme.cards[4].deep).rotationEffect(.degrees(20)).offset(x:58*u,y:78*u)
        }
    }
    // A bank account: a check, with the line of numbers at its foot.
    private func check(_ u: CGFloat) -> some View {
        ZStack(alignment:.topLeading) {
            sheet; colors.light.opacity(0.16)
            line(u,26,4.4,colors.deep).offset(x:6*u,y:6*u)
            RoundedRectangle(cornerRadius:1.4*u).stroke(Theme.print,lineWidth:0.9*u).frame(width:18*u,height:8*u).offset(x:76*u,y:14*u)
            line(u,62,2.4).offset(x:6*u,y:18*u)
            line(u,84,2.4).offset(x:6*u,y:26*u)
            line(u,28,2.4).offset(x:66*u,y:34*u)
            HStack(spacing:2*u) { ForEach([12,16,7] as [CGFloat],id:\.self) { line(u,$0,3.2,Theme.strip.opacity(0.7)) } }.offset(x:6*u,y:39.5*u)
        }
    }
    // A Social Security card: light, with a seal.
    private func seal(_ u: CGFloat) -> some View {
        ZStack(alignment:.topLeading) {
            sheet; colors.light.opacity(0.22)
            Circle().stroke(colors.deep.opacity(0.55),lineWidth:1.6*u).frame(width:18*u,height:18*u).offset(x:7*u,y:7*u)
            line(u,46,5,colors.deep).offset(x:31*u,y:10*u)
            line(u,40,3).offset(x:31*u,y:20*u)
            line(u,56,5.5,Theme.strip.opacity(0.6)).offset(x:22*u,y:33*u)
            line(u,38,3).offset(x:31*u,y:47*u)
        }
    }
    // An identity card with a person, or a registration with a car.
    private func idCard(_ u: CGFloat) -> some View {
        let car = item.kind == .vehicle
        return ZStack(alignment:.topLeading) {
            sheet
            ground.frame(width:100*u,height:13*u)
            line(u,30,4,.white.opacity(0.9)).offset(x:6*u,y:4.5*u)
            RoundedRectangle(cornerRadius:2*u,style:.continuous).fill(colors.light.opacity(0.24)).frame(width:24*u,height:30*u)
                .overlay { Image(systemName:car ? "car.fill" : "person.fill").font(.system(size:(car ? 13 : 17)*u)).foregroundStyle(colors.deep) }
                .offset(x:7*u,y:21*u)
            line(u,40,4).offset(x:38*u,y:23*u)
            line(u,48,3).offset(x:38*u,y:32*u)
            line(u,32,3).offset(x:38*u,y:40*u)
        }
    }
}

extension View {
    // The things lie on the ground, they do not float.
    func lying(_ size: CGFloat = 1) -> some View { shadow(color:.black.opacity(0.16),radius:5*size,y:3*size) }
}

// The app's own sign, as on its icon.
struct AppMark: View {
    var size: CGFloat = 104
    var body: some View {
        Sign(size:size,colors:Theme.sign).clipShape(RoundedRectangle(cornerRadius:size*0.225,style:.continuous)).accessibilityHidden(true)
    }
}
