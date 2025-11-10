//
//  SampleHandler.swift
//  broadcast
//
//  Created by Nikola Shabanov on 30.01.24.
//

import ReplayKit
import WebRTC
import CocoaAsyncSocket

class ReplayKitVideoCapturer: RTCVideoCapturer {
    // You can override methods if needed, but in this case the dummy just exists to satisfy the API.
}

class SocketServer2: NSObject, GCDAsyncSocketDelegate {
    var socket: GCDAsyncSocket?
        var connectedSockets: [GCDAsyncSocket] = []
        
        // Callback to deliver received JSON messages along with the originating socket.
        var onJSONMessageReceived: (([String: Any], GCDAsyncSocket) -> Void)?

        override init() {
            super.init()
            socket = GCDAsyncSocket(delegate: self, delegateQueue: DispatchQueue.main)
        }
        
        func startServer(onPort port: UInt16) {
            do {
                try socket?.accept(onPort: port)
                print("Server started on port \(port)")
            } catch let error {
                print("Error starting server: \(error)")
            }
        }
        
        // Called when a new client connects.
        func socket(_ sock: GCDAsyncSocket, didAcceptNewSocket newSocket: GCDAsyncSocket) {
            print("Accepted new socket from \(newSocket.connectedHost ?? "unknown"):\(newSocket.connectedPort)")
            connectedSockets.append(newSocket)
            // Start reading data from the new socket.
            newSocket.readData(withTimeout: -1, tag: 0)
        }
        
        // Called when data is read from a socket.
        func socket(_ sock: GCDAsyncSocket, didRead data: Data, withTag tag: Int) {
            // Attempt to parse the data as JSON.
            do {
                if let jsonObject = try JSONSerialization.jsonObject(with: data, options: []) as? [String: Any] {
                    print("Received JSON: \(jsonObject)")
                    // Deliver the JSON message to any registered callback.
                    onJSONMessageReceived?(jsonObject, sock)
                } else {
                    print("Received data is not a valid JSON object")
                }
            } catch {
                print("Error parsing JSON: \(error)")
            }
            // Continue reading data.
            sock.readData(withTimeout: -1, tag: 0)
        }
        
        func socketDidDisconnect(_ sock: GCDAsyncSocket, withError err: Error?) {
            if let index = connectedSockets.firstIndex(of: sock) {
                print("Socket disconnected: \(sock.connectedHost ?? "unknown"):\(sock.connectedPort)")
                connectedSockets.remove(at: index)
            }
        }
        
        // Send a JSON message to all connected clients.
        func sendJSONMessage(_ message: [String: Any]) {
            do {
                let data = try JSONSerialization.data(withJSONObject: message, options: [])
                for clientSocket in connectedSockets {
                    clientSocket.write(data, withTimeout: -1, tag: 0)
                }
            } catch {
                print("Error serializing JSON: \(error)")
            }
        }
        
        // Optionally, send a JSON message to a specific socket.
        func sendJSONMessage(_ message: [String: Any], toSocket socket: GCDAsyncSocket) {
            do {
                let data = try JSONSerialization.data(withJSONObject: message, options: [])
                socket.write(data, withTimeout: -1, tag: 0)
            } catch {
                print("Error serializing JSON: \(error)")
            }
        }
}

extension Notification.Name {
    static let socketMessageReceived = Notification.Name("socketMessageReceived")
}

class SignalingWebSocketClient {
    private var webSocketTask: URLSessionWebSocketTask?
    var onMessageReceived: (([String: Any]) -> Void)?
    
    init(url: URL) {
        let session = URLSession(configuration: .default)
        webSocketTask = session.webSocketTask(with: url)
    }
    
    func connect() {
        webSocketTask?.resume()
        receiveMessage()
    }
    
    func disconnect() {
        webSocketTask?.cancel(with: .goingAway, reason: nil)
    }
    
    func send(message: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: message, options: []) else {
            print("Error serializing message")
            return
        }
        let wsMessage = URLSessionWebSocketTask.Message.data(data)
        webSocketTask?.send(wsMessage) { error in
            if let error = error {
                print("WebSocket send error: \(error)")
            }
        }
    }
    
    private func receiveMessage() {
        webSocketTask?.receive { [weak self] result in
            switch result {
            case .failure(let error):
                print("WebSocket receive error: \(error)")
            case .success(let message):
                switch message {
                case .data(let data):
                    if let json = try? JSONSerialization.jsonObject(with: data, options: []) as? [String: Any] {
                        self?.onMessageReceived?(json)
                    }
                case .string(let text):
                    if let data = text.data(using: .utf8),
                       let json = try? JSONSerialization.jsonObject(with: data, options: []) as? [String: Any] {
                        self?.onMessageReceived?(json)
                    }
                @unknown default:
                    break
                }
            }
            self?.receiveMessage()  // Continue listening for more messages.
        }
    }
}

//class SignalingSocketClient: NSObject, GCDAsyncSocketDelegate {
//    var socket: GCDAsyncSocket?
//    var host: String
//    var port: UInt16
//
//    // A simple callback to deliver received signaling messages to the handler
//    var onMessageReceived: (([String: Any]) -> Void)?
//
//    init(host: String, port: UInt16) {
//        self.host = host
//        self.port = port
//        super.init()
//        socket = GCDAsyncSocket(delegate: self, delegateQueue: DispatchQueue.main)
//    }
//
//    func connect() {
//        do {
//            try socket?.connect(toHost: host, onPort: port)
//        } catch let error {
//            print("Error connecting to signaling server: \(error)")
//        }
//    }
//
//    func sendMessage(_ message: [String: Any]) {
//        // Serialize the message as JSON.
//        guard let data = try? JSONSerialization.data(withJSONObject: message, options: []) else {
//            print("Error serializing signaling message")
//            return
//        }
//        socket?.write(data, withTimeout: -1, tag: 0)
//    }
//
//    // MARK: - GCDAsyncSocketDelegate
//
//    func socket(_ sock: GCDAsyncSocket, didConnectToHost host: String, port: UInt16) {
//        print("Connected to signaling server \(host):\(port)")
//        // Start reading data indefinitely.
//        sock.readData(withTimeout: -1, tag: 0)
//    }
//
//    func socket(_ sock: GCDAsyncSocket, didRead data: Data, withTag tag: Int) {
//        // Parse JSON message.
//        if let message = try? JSONSerialization.jsonObject(with: data, options: []) as? [String: Any] {
//            print("Received signaling message: \(message)")
//            // Pass the message to the handler.
//            onMessageReceived?(message)
//        }
//        // Continue reading.
//        sock.readData(withTimeout: -1, tag: 0)
//    }
//
//    func socketDidDisconnect(_ sock: GCDAsyncSocket, withError err: Error?) {
//        print("Disconnected from signaling server: \(err?.localizedDescription ?? "No error")")
//    }
//}

class SampleHandler: RPBroadcastSampleHandler, RTCPeerConnectionDelegate {
    // WebRTC properties
    var peerConnectionFactory: RTCPeerConnectionFactory!
    var videoSource: RTCVideoSource!
    var videoTrack: RTCVideoTrack!
    var peerConnection: RTCPeerConnection!
    var replayKitCapturer: ReplayKitVideoCapturer!
    
    // Socket server for signaling
    var socketServer: SocketServer2!
    
    override func broadcastStarted(withSetupInfo setupInfo: [String : NSObject]?) {
        // Start the socket server—assume port 9500. Forward this port to the host.
        socketServer = SocketServer2()
        socketServer.startServer(onPort: 9500)
        
        // Listen for incoming signaling messages via NotificationCenter.
        NotificationCenter.default.addObserver(self, selector: #selector(handleSocketMessage(notification:)), name: .socketMessageReceived, object: nil)
        
        // Initialize WebRTC
        RTCPeerConnectionFactory.initialize()
        peerConnectionFactory = RTCPeerConnectionFactory()
        videoSource = peerConnectionFactory.videoSource()
        videoTrack = peerConnectionFactory.videoTrack(with: videoSource, trackId: "broadcastVideo0")
        replayKitCapturer = ReplayKitVideoCapturer(delegate: videoSource)
        
        // Configure peer connection
        let configuration = RTCConfiguration()
        configuration.iceServers = [RTCIceServer(urlStrings: ["stun:stun.l.google.com:19302"])]
        let constraints = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
        peerConnection = peerConnectionFactory.peerConnection(with: configuration, constraints: constraints, delegate: self)
        
        // Add video track to media stream and to the peer connection.
        let stream = peerConnectionFactory.mediaStream(withStreamId: "broadcastStream")
        stream.addVideoTrack(videoTrack)
        peerConnection.add(stream)
        
        // In this case, we expect the remote (e.g. your React UI) to initiate the offer.
        // So we wait for an incoming offer message from the signaling server.
        NSLog("Broadcast extension (as signaling server) started and waiting for connection")
    }
    
    @objc func handleSocketMessage(notification: Notification) {
        guard let message = notification.object as? [String: Any],
              let type = message["type"] as? String else { return }
        
        switch type {
        case "offer":
            // Remote peer (React UI) sends an offer.
            if let sdpString = message["sdp"] as? String {
                let remoteOffer = RTCSessionDescription(type: .offer, sdp: sdpString)
                peerConnection.setRemoteDescription(remoteOffer) { [weak self] error in
                    if let error = error {
                        print("Error setting remote description: \(error.localizedDescription)")
                    } else {
                        // Create an answer.
                        let constraints = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
                        self?.peerConnection.answer(for: constraints) { answer, error in
                            guard let answer = answer else {
                                print("Error creating answer: \(error?.localizedDescription ?? "Unknown error")")
                                return
                            }
                            self?.peerConnection.setLocalDescription(answer) { error in
                                if let error = error {
                                    print("Error setting local description: \(error.localizedDescription)")
                                } else {
                                    let answerMessage: [String: Any] = [
                                        "type": "answer",
                                        "sdp": answer.sdp
                                    ]
                                    self?.socketServer.sendJSONMessage(answerMessage)
                                }
                            }
                        }
                    }
                }
            }
        case "candidate":
            if let candidateString = message["candidate"] as? String,
               let sdpMid = message["sdpMid"] as? String,
               let sdpMLineIndex = message["sdpMLineIndex"] as? Int32 {
                let candidate = RTCIceCandidate(sdp: candidateString, sdpMLineIndex: sdpMLineIndex, sdpMid: sdpMid)
                peerConnection.add(candidate, completionHandler: { error in
                    if let error = error {
                        print("Error adding ICE candidate: \(error.localizedDescription)")
                    } else {
                        print("Successfully added ICE candidate")
                    }
                })
            }
        default:
            print("Unhandled signaling message type: \(type)")
        }
    }
    
    override func processSampleBuffer(_ sampleBuffer: CMSampleBuffer, with sampleBufferType: RPSampleBufferType) {
        guard sampleBufferType == .video else { return }
        autoreleasepool {
            guard let imageBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
                NSLog("Unable to get image buffer")
                return
            }
            let rtcPixelBuffer = RTCCVPixelBuffer(pixelBuffer: imageBuffer)
            let timestampNs = Int64(CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sampleBuffer)) * Double(NSEC_PER_SEC))
            let rtcFrame = RTCVideoFrame(buffer: rtcPixelBuffer, rotation: ._0, timeStampNs: timestampNs)
            videoSource.capturer(replayKitCapturer, didCapture: rtcFrame)
        }
    }
    
    // MARK: - RTCPeerConnectionDelegate Methods
    
    @objc(peerConnection:didChangeSignalingState:) func peerConnection(_ peerConnection: RTCPeerConnection, didChange stateChanged: RTCSignalingState) {
        print("Signaling state changed: \(stateChanged.rawValue)")
    }
    
    @objc(peerConnection:didAddStream:) func peerConnection(_ peerConnection: RTCPeerConnection, didAdd stream: RTCMediaStream) {
        print("Received remote stream")
    }
    
    @objc(peerConnection:didRemoveStream:) func peerConnection(_ peerConnection: RTCPeerConnection, didRemove stream: RTCMediaStream) {
        print("Removed remote stream")
    }
    
    @objc func peerConnectionShouldNegotiate(_ peerConnection: RTCPeerConnection) {
        print("Peer connection should negotiate")
    }
    
    @objc(peerConnection:didChangeIceConnectionState:) func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceConnectionState) {
        print("ICE connection state changed: \(newState.rawValue)")
    }
    
    @objc(peerConnection:didChangeIceGatheringState:) func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceGatheringState) {
        print("ICE gathering state changed: \(newState.rawValue)")
    }
    
    @objc(peerConnection:didGenerateIceCandidate:) func peerConnection(_ peerConnection: RTCPeerConnection, didGenerate candidate: RTCIceCandidate) {
        // When a new ICE candidate is generated, send it via the signaling channel.
        let message: [String: Any] = [
            "type": "candidate",
            "candidate": candidate.sdp,
            "sdpMid": candidate.sdpMid ?? "",
            "sdpMLineIndex": candidate.sdpMLineIndex
        ]
        socketServer.sendJSONMessage(message)
    }
    
    @objc(peerConnection:didRemoveIceCandidates:) func peerConnection(_ peerConnection: RTCPeerConnection, didRemove candidates: [RTCIceCandidate]) {
        // Handle candidate removals if needed.
    }
    
    // Newer versions of WebRTC require this delegate method.
    @objc(peerConnection:didOpenDataChannel:) func peerConnection(_ peerConnection: RTCPeerConnection, didOpen dataChannel: RTCDataChannel) {
        print("Data channel opened")
    }
}
